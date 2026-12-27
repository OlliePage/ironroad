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
            PadLiftRecord(record: chosen, history: place.history(of: chosen, settings: settings), diaries: diaries,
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
