import IronroadCore
import SwiftUI

/// Every lift done, with one lift's record and history beside the list.
struct PadLogLifts: View {
    @ObservedObject var model: PhoneLogLiftsViewModel
    let place: LogPlace
    @ObservedObject var settings: ConnectionSettings
    let diaries: PhoneDiaryStore
    let layout: LogPageLayout
    let height: CGFloat
    let top: CGFloat
    var isSearching: FocusState<Bool>.Binding
    let refresh: @MainActor () async -> Void

    var body: some View {
        DiaryBookObserving(diaries: diaries) { book in
            let lifts = LogLiftsPresentation.rows(LogLiftsPresentation.merge(model.payloads), query: "", diaries: book)
            if model.hasLoadedOnce, !lifts.isEmpty {
                columns(lifts, book: book)
            } else {
                ScrollView {
                    state.frame(maxWidth: 440).padding(.top, 44).frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .refreshable { await refresh() }
                .padding(.top, top)
            }
        }
        .task { await model.loadIfNeeded() }
        .task { await diaries.refreshIfStale() }
        #if DEBUG
        .onChange(of: model.payloads, initial: true) { _, payloads in
            place.openWords(lifts: LogLiftsPresentation.rows(LogLiftsPresentation.merge(payloads), query: "", diaries: nil).map(\.lift))
        }
        #endif
        .containerIdentifier("phone.log.lifts")
    }

    @ViewBuilder
    private var state: some View {
        if settings.configuration == nil {
            PhoneConnectPrompt()
        } else if model.hasLoadedOnce {
            PhoneLogMessagePanel(title: LiftRecordCopy.logLiftsHeading(0), message: LiftRecordCopy.logLiftsEmpty,
                                 icon: .pixels(InterfacePixelArt.lift), seed: 2_951)
        } else if let message = model.errorMessage, !model.isLoading {
            PhoneLogMessagePanel(title: LiftRecordCopy.unavailableTitle, message: message,
                                 icon: .pixels(PhoneLogPixelArt.lock), seed: 2_952, actionTitle: "TRY AGAIN") {
                Task { await model.refresh() }
            }
        } else {
            PhoneLogLoadingPanel(label: LiftRecordCopy.loading)
        }
    }

    @ViewBuilder
    private func columns(_ lifts: [LogLiftRow], book: DiariesPayload?) -> some View {
        // The most-done lift until one is opened. Its figures are the newest
        // read; one that has left the list keeps the ones it was opened with.
        let chosen = place.lift.map { open in lifts.first { $0.lift.key == open.key }?.lift ?? open } ?? lifts[0].lift
        let covered = layout.columns == .one && place.isLiftOpened
        PadLogLiftList(model: model, place: place, chosenKey: layout.columns == .one ? nil : chosen.key,
                       count: lifts.count, book: book, layout: layout, isSearching: isSearching, refresh: refresh)
            .frame(width: layout.list + (layout.columns == .one ? 0 : layout.reach), height: height - top, alignment: .leading)
            .offset(y: top)
            .opacity(covered ? 0 : 1)
            .allowsHitTesting(!covered)
            .zIndex(1)
        if layout.columns != .one || covered {
            let width = layout.workout(hasInspector: false)
            PadLogLiftRecord(record: chosen, history: place.history(of: chosen, settings: settings), diaries: diaries,
                             width: width - 2 * PadLogColumn.sides(isCompact: layout.isCompact),
                             close: covered ? { place.closeLift() } : nil)
                .id(chosen.key)
                .frame(width: width, height: height)
                .background { Color.clear.padWorkPane(padding: 0) }
                .offset(x: layout.columns == .one ? 0 : layout.list + layout.gap)
        }
    }
}

private struct PadLogLiftList: View {
    @ObservedObject var model: PhoneLogLiftsViewModel
    @Bindable var place: LogPlace
    let chosenKey: String?
    let count: Int
    let book: DiariesPayload?
    let layout: LogPageLayout
    var isSearching: FocusState<Bool>.Binding
    let refresh: @MainActor () async -> Void

    private var neck: CGFloat? { layout.columns == .one ? nil : 14 + layout.gap }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            VStack(alignment: .leading, spacing: 11) {
                if let status = model.historyStatus, let line = LiftRecordCopy.historyStatus(status) {
                    Text(line).font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                IronroadStyle.numberText(LiftRecordCopy.logLiftsHeading(count), size: 18)
                    .foregroundStyle(IronroadStyle.figure)
                search
                if let failure = model.partialFailureMessage {
                    Text(failure).font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.lagging)
                }
            }
            .frame(width: layout.list - 28, alignment: .leading)
            rows
        }
        .padding(.leading, 14)
        .padding(.top, 18)
        .background(alignment: .leading) {
            Color.clear
                .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 7, seed: 2_950)
                .frame(width: layout.list)
        }
    }

    private var search: some View {
        HStack(spacing: 9) {
            PixelIcon(rows: PadLogPixelArt.magnifier).frame(width: 18, height: 18)
            TextField("", text: $place.liftQuery,
                      prompt: Text("Search lifts").font(IronroadStyle.gameFont(size: 17)).foregroundStyle(IronroadStyle.muted))
                .font(IronroadStyle.gameFont(size: 17))
                .foregroundStyle(IronroadStyle.cream)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.done)
                .focused(isSearching)
                .frame(minHeight: 46)
                .accessibilityIdentifier("phone.log.lifts.search.field")
            if !place.liftQuery.isEmpty {
                PadLogCloseMark(identifier: "phone.log.lifts.search.clear") { place.liftQuery = "" }
            }
        }
        .padding(.leading, 14)
        .padLogBox(fill: IronroadStyle.inset.opacity(0.45), border: PadLogStyle.boxEdge, radius: 5)
    }

    @ViewBuilder
    private var rows: some View {
        let shown = LogLiftsPresentation.rows(LogLiftsPresentation.merge(model.payloads), query: place.liftQuery, diaries: book)
        ScrollViewReader { list in
            ScrollView {
                LazyVStack(spacing: 7) {
                    if shown.isEmpty {
                        Text(LiftRecordCopy.logLiftsNoMatch(place.liftQuery.trimmingCharacters(in: .whitespacesAndNewlines)))
                            .font(IronroadStyle.gameFont(size: 17)).foregroundStyle(IronroadStyle.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier("phone.log.lifts.no-match")
                    }
                    ForEach(shown) { row in
                        let isChosen = row.lift.key == chosenKey
                        Button { place.openLift(row.lift) } label: { PadLogLiftRow(row: row, isChosen: isChosen) }
                            .buttonStyle(.plain)
                            .padHover(cornerRadius: 6)
                            .padChosen(isChosen, joins: neck == nil ? nil : .trailing, gap: neck ?? 0, cornerRadius: 6)
                            .zIndex(isChosen ? 1 : 0)
                            .accessibilityIdentifier("phone.log.lifts.lift.\(row.id.replacingOccurrences(of: " ", with: "-"))")
                    }
                }
                .frame(width: layout.list - 28)
                .padding(.vertical, 1)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentMargins(.bottom, 14, for: .scrollContent)
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .refreshable { await refresh() }
            .mask(PhonePanelViewportFade())
            .onAppear { if place.isLiftOpened, let chosenKey { list.scrollTo(chosenKey) } }
            .onChange(of: chosenKey) { _, key in
                if let key { withAnimation(.easeOut(duration: 0.15)) { list.scrollTo(key) } }
            }
        }
    }
}

private struct PadLogLiftRow: View {
    let row: LogLiftRow
    let isChosen: Bool

    var body: some View {
        HStack(spacing: 11) {
            PadLogPicture(icon: row.row.pictureTemplateIDs.lazy.compactMap { ExercisePicture.assetName(templateID: $0) }.first
                .map(PhoneLogIcon.asset) ?? .skill(row.skill), size: 64)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(row.row.name)
                        .font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.cream)
                        .lineLimit(2).multilineTextAlignment(.leading)
                    if row.isDiaryMarked { DiaryMarkIcon(identifier: "phone.log.lifts.lift.diary-mark") }
                }
                Text(row.skill.displayName.uppercased())
                    .font(IronroadStyle.font(.label, size: 15)).tracking(0.4).foregroundStyle(IronroadStyle.header)
                    .lineLimit(1)
                if let best = row.row.bestText {
                    IronroadStyle.numberText(best, size: 16).foregroundStyle(IronroadStyle.muted).lineLimit(1)
                }
            }
            Spacer(minLength: 2)
            VStack(spacing: 3) {
                IronroadStyle.numberText(row.row.countText, size: 21).foregroundStyle(IronroadStyle.figure)
                Text(row.row.countCaption.uppercased())
                    .font(IronroadStyle.font(.label, size: 15)).foregroundStyle(IronroadStyle.header).lineLimit(1)
            }
            .fixedSize()
        }
        .padding(.leading, 6).padding(.trailing, 13).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padLogBox(fill: isChosen ? PadLogStyle.chosenFill : PadLogStyle.rowFill, border: PadLogStyle.rowEdge, radius: 6)
        .contentShape(Rectangle())
    }
}

/// One lift's workouts, read once and kept while its record is open.
@MainActor
final class PadLogLiftHistory: ObservableObject {
    typealias Read = @MainActor @Sendable () async throws -> [LiftHistoryRow]

    @Published private(set) var rows: [LiftHistoryRow]?
    @Published private(set) var failed = false
    private let read: Read
    private var generation = 0

    init(read: @escaping Read) { self.read = read }

    /// A read that fails leaves the rows already here.
    func refresh() async {
        generation += 1
        let run = generation
        failed = false
        do {
            let latest = try await read()
            if run == generation { rows = latest }
        } catch {
            if run == generation, !Task.isCancelled, !(error is CancellationError) { failed = true }
        }
    }
}

/// A lift's figures and its history: side by side where the pane has room for
/// both, else one below the other.
private struct PadLogLiftRecord: View {
    let record: LiftRecordPayload
    @ObservedObject var history: PadLogLiftHistory
    let diaries: PhoneDiaryStore
    let width: CGFloat
    /// Set where the record covers the list.
    let close: (() -> Void)?

    private var cards: CGFloat { min(408, (width * 0.52).rounded()) }

    var body: some View {
        VStack(spacing: 0) {
            if let close { PhonePanelBackRow(action: close) }
            if width >= 600 {
                HStack(alignment: .top, spacing: 0) {
                    scroll { figures }.frame(width: cards)
                    Rectangle().fill(PadLogStyle.rowEdge).frame(width: 1).padding(.vertical, 14).padding(.horizontal, 19)
                    scroll { workouts }
                }
                .padding(.horizontal, (width - cards < 340) ? 14 : 18)
            } else {
                scroll { figures; workouts.padding(.top, 6) }.padding(.horizontal, 18)
            }
        }
        .padding(.vertical, PadPanes.outlineWidth)
        // Kept while it is open, and read again when the lift is done again.
        .task(id: record.sessions) { await history.refresh() }
        .task { await diaries.refreshIfStale() }
        .containerIdentifier("phone.lift.\(record.key).record")
    }

    private func scroll(@ViewBuilder _ content: () -> some View) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) { content() }.padding(.vertical, 16)
        }
        .contentMargins(.bottom, 0, for: .scrollContent)
        .scrollIndicators(.hidden)
        .refreshable { await history.refresh() }
    }

    @ViewBuilder
    private var figures: some View {
        hero
        counts
        HStack(spacing: 12) {
            fact(LiftRecordCopy.bestHeading,
                 record.bestEstimatedOneRepMaxKilograms.map(SkillLiftsPresentation.kilograms) ?? LiftRecordCopy.bestBodyweight,
                 LiftRecordCopy.bestNote)
            fact(LiftRecordCopy.volumeHeading, SkillLiftsPresentation.volume(record.lifetimeVolumeKilograms),
                 LiftRecordCopy.volumeNote)
        }
        .fixedSize(horizontal: false, vertical: true)
        DiaryBookObserving(diaries: diaries) { book in
            let rows = DiaryCountsTowardsPresentation.rows(book, variantTemplateIDs: Set(record.variants.map(\.templateID)))
            if !rows.isEmpty { countsTowards(rows) }
        }
        if !record.milestones.isEmpty { milestones }
    }

    private var hero: some View {
        HStack(spacing: 14) {
            PadLogPicture(icon: record.variants.sorted { $0.sessions > $1.sessions }.lazy
                .compactMap { ExercisePicture.assetName(templateID: $0.templateID) }.first
                .map(PhoneLogIcon.asset) ?? .skill(record.skill), size: 66)
            VStack(alignment: .leading, spacing: 8) {
                Text(record.name.uppercased())
                    .font(IronroadStyle.gameFont(size: 23)).foregroundStyle(IronroadStyle.figure).lineLimit(2)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                    .fixedSize(horizontal: false, vertical: true)
                label(record.firstLoggedAt.map {
                    "\(record.skill.displayName.uppercased()) · " + LiftRecordCopy.since(date: SkillLiftsPresentation.date($0))
                } ?? record.skill.displayName.uppercased())
            }
            Spacer(minLength: 0)
        }
    }

    private var counts: some View {
        card(seed: 2_802) {
            label(LiftRecordCopy.countHeading)
            HStack(spacing: 0) {
                count(record.sessions, LiftRecordCopy.timesUnit.uppercased())
                upright
                count(record.workingSets, LiftRecordCopy.setsLabel)
                upright
                count(record.repetitions, LiftRecordCopy.repsLabel)
            }
            if let next = record.nextMilestone {
                HStack(alignment: .firstTextBaseline) {
                    IronroadStyle.numberText(LiftRecordCopy.nextMilestone(name: record.name, next), size: 16)
                        .foregroundStyle(IronroadStyle.cream).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    IronroadStyle.numberText(LiftRecordCopy.remaining(next), size: 16)
                        .foregroundStyle(IronroadStyle.muted).lineLimit(1)
                }
                .padding(.top, 2)
                PadLogBar(value: next.progress, height: 6)
            }
        }
    }

    private var upright: some View {
        Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.5)).frame(width: 1, height: 50)
    }

    private func count(_ value: Int, _ unit: String) -> some View {
        VStack(spacing: 6) {
            IronroadStyle.numberText(SkillLiftsPresentation.count(value), size: 25)
                .foregroundStyle(IronroadStyle.figure).lineLimit(1).minimumScaleFactor(0.6)
            label(unit)
        }
        .frame(maxWidth: .infinity)
    }

    private func fact(_ heading: String, _ value: String, _ basis: String) -> some View {
        card(seed: 2_803) {
            VStack(alignment: .leading, spacing: 7) {
                label(heading)
                IronroadStyle.numberText(value, size: 21).foregroundStyle(IronroadStyle.figure)
                    .lineLimit(1).minimumScaleFactor(0.6)
                IronroadStyle.numberText(basis, size: 15).foregroundStyle(IronroadStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
    }

    private func countsTowards(_ rows: [DiaryCountsTowardsRow]) -> some View {
        card(seed: 2_806) {
            HStack(spacing: 9) {
                DiaryMarkIcon(size: 18, identifier: "phone.lift.\(record.key).counts-towards.icon")
                label(DiaryCopy.countsTowardsHeading)
            }
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: 5) {
                    Text("\(row.diaryName) · \(row.tierName)")
                        .font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.muted)
                    IronroadStyle.numberText(row.taskText, size: 16).foregroundStyle(IronroadStyle.cream)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityIdentifier("phone.lift.\(record.key).counts-towards.\(row.id)")
            }
        }
        .containerIdentifier("phone.lift.\(record.key).counts-towards")
    }

    private var milestones: some View {
        card(seed: 2_805) {
            label(LiftRecordCopy.milestonesHeading)
            ForEach(Array(record.milestones.enumerated()), id: \.offset) { _, milestone in
                HStack(alignment: .firstTextBaseline) {
                    IronroadStyle.numberText(LiftRecordCopy.milestoneListLabel(name: record.name, milestone), size: 17)
                        .foregroundStyle(IronroadStyle.levelUp).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    IronroadStyle.numberText(SkillLiftsPresentation.date(milestone.reachedAt), size: 16)
                        .foregroundStyle(IronroadStyle.muted).lineLimit(1)
                }
            }
        }
    }

    @ViewBuilder
    private var workouts: some View {
        label(LiftRecordCopy.historyHeading).padding(.top, 3)
            .accessibilityIdentifier("phone.lift.\(record.key).history")
        if let rows = history.rows {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 9) {
                        Rectangle().fill(PadLogStyle.rowEdge).frame(height: 1).padding(.bottom, 3)
                        IronroadStyle.numberText(row.dateText, size: 17).foregroundStyle(IronroadStyle.cream)
                        // A set that does not fit goes to the next line whole.
                        IronroadStyle.numberText(row.sets.map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") }
                            .joined(separator: "  ·  "), size: 16)
                            .foregroundStyle(IronroadStyle.muted).fixedSize(horizontal: false, vertical: true)
                        if let best = row.newBestText { PhoneNewBestSentence(text: best, size: 16) }
                    }
                }
            }
        } else if history.failed {
            Text(LiftRecordCopy.historyUnavailable)
                .font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
            Button { Task { await history.refresh() } } label: {
                Text("TRY AGAIN")
                    .font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.figure)
                    .frame(minWidth: 88, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padHover()
        } else {
            HStack(spacing: 9) {
                ProgressView().controlSize(.small).tint(IronroadStyle.figure)
                Text(LiftRecordCopy.historyLoading)
                    .font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.muted)
            }
        }
    }

    private func card(seed: UInt64, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 11) { content() }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 7,
                          seed: record.skill.designSeed &+ seed)
    }

    private func label(_ text: String) -> some View {
        IronroadStyle.numberText(text, size: 15).tracking(0.5).foregroundStyle(IronroadStyle.header)
            .lineLimit(1).minimumScaleFactor(0.8)
    }
}

/// How much of a whole is done.
struct PadLogBar: View {
    let value: Double
    let height: CGFloat

    var body: some View {
        GeometryReader { proxy in
            Rectangle().fill(IronroadStyle.levelUp).frame(width: proxy.size.width * min(max(value, 0), 1))
        }
        .frame(height: height)
        .background(IronroadStyle.inset)
    }
}

/// A small cross, with a finger's room around it.
struct PadLogCloseMark: View {
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            PixelIcon(rows: PadLogPixelArt.cross)
                .frame(width: 15, height: 15)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padHover(cornerRadius: 5)
        .accessibilityIdentifier(identifier)
    }
}

enum PadLogPixelArt {
    static let magnifier = [
        "...gggg.....", ".ggg..ggg...", ".gg....gg...", "gg......gg..", "gg......gg..", "gg......gg..",
        ".gg....gg...", ".ggg..gggg..", "...gggg.ggg.", ".........ggg", "..........gg", "............"
    ]
    static let cross = [
        "ww......ww", "www....www", ".www..www.", "..wwwwww..", "...wwww...",
        "...wwww...", "..wwwwww..", ".www..www.", "www....www", "ww......ww"
    ]
}
