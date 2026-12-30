import IronroadCore
import SwiftUI

/// Choosing what to do: the same screen for a day in the week and for now.
/// It holds nothing. `ChooserModel` says what is in it, and `ChooserActions` what happens.
struct ChooserScreen<Exercises: View>: View {
    let model: ChooserModel
    let look: ChooserLook
    @Binding var search: String
    /// Nil where there is one list only, and then there is no switch.
    let list: Binding<ChooserList>?
    let actions: ChooserActions
    @ViewBuilder let exercises: Exercises

    @Environment(\.shellLayout) private var shellLayout
    @Environment(\.smithRoute) private var smithRoute
    @FocusState private var isSearching: Bool
    @State private var places = ChooserPlaces()
    /// Room under the last row, where the list has to stand so low as it opens that there would be none.
    @State private var foot: CGFloat = 0
    /// The routine that is held, and the one let go on New folder, which waits for a name.
    @State private var carried: ChooserCarried?
    @State private var naming: String?
    /// The list's own place on the chooser.
    @State private var area: CGRect = .zero

    private var showsExercises: Bool { list?.wrappedValue == .exercises }
    /// An iPhone's keyboard takes half the page, so until it has gone what is left is the rows'.
    private var isTyping: Bool { (isSearching || naming != nil) && !look.isBeside }

    var body: some View {
        VStack(alignment: .leading, spacing: shellLayout.chooserGap) {
            if look.hasHeader { ChooserHeader(words: model.topLine, isBusy: look.isBusy, make: showsExercises ? nil : actions.make, back: actions.back) }
            if let list, !isTyping { ChooserSwitch(list: list) }
            if showsExercises {
                exercises
            } else {
                if !isTyping, actions.find == nil { ChooserTally(model: model) }
                ChooserSearch(search: $search, look: look, focus: $isSearching, find: actions.find, refresh: actions.refresh)
                if let words = look.updateWords { ChooserUpdateLine(words: words) }
                rows
                if !isTyping {
                    ChooserButton(model: model, isBusy: look.isBusy, height: look.isBeside ? 60 : 56,
                                  withTally: actions.find != nil, press: actions.press)
                }
            }
        }
        .overlay(alignment: .topLeading) { held }
        .coordinateSpace(.named(ChooserHold.space))
        .sensoryFeedback(.impact, trigger: carried == nil) { _, isDown in !isDown && Vibration.isOn() }
        // Its button stands under the rows, so they end at it.
        .contentMargins(.bottom, 0, for: .scrollContent)
        .containerIdentifier("chooser")
    }

    /// What was looked for is found, so the keyboard goes and the button is back.
    private func choose(_ act: () -> Void) {
        // The finger that let a routine go does not press the row under it as well.
        guard carried == nil else { return }
        if isTyping { isSearching = false }
        act()
    }

    // MARK: - Into a folder

    private var shelves: ChooserShelfLayout? {
        guard let carried, let folders = actions.folders else { return nil }
        return ChooserShelfLayout(folderIDs: folders.folders.map(\.folderID), isLoose: folders.place(carried.routineID) == nil, height: area.height)
    }

    private func hold(_ row: ChooserModel.Row) -> ChooserHold {
        var routineID: String?
        if case .routine(let id) = row.id { routineID = id }
        return ChooserHold(isOn: routineID != nil && actions.folders != nil && naming == nil && !look.isBusy) { finger in
            guard let routineID else { return }
            isSearching = false
            withAnimation(.easeOut(duration: 0.15)) { carried = ChooserCarried(row: row, routineID: routineID, finger: finger) }
        } moved: { carried?.follow($0) } ended: { finger in
            if let finger { letGo(at: finger) }
            // Once this touch is over, so that the button under the finger still knows it for a hold.
            Task { withAnimation(.easeOut(duration: 0.15)) { carried = nil } }
        }
    }

    private func letGo(at finger: CGPoint) {
        guard let carried, carried.isMoved, let folders = actions.folders, let shelf = shelves?.shelf(at: finger.y - area.minY) else { return }
        switch shelf {
        case .new: naming = carried.routineID
        case .none: put(carried.routineID, .none)
        case .folder(let id): if folders.place(carried.routineID) != id { put(carried.routineID, .folder(id)) }
        }
    }

    private func put(_ routineID: String, _ place: RoutineMoveRequest.Place) {
        guard let folders = actions.folders else { return }
        // It says itself where the routine went, or why it did not.
        Task { if await folders.move(routineID, place) { naming = nil } }
    }

    /// The row in the player's hand, over everything else.
    @ViewBuilder private var held: some View {
        if let carried {
            // It leans after the finger, and never past the list's own edges, which cut it.
            let room = area.width * 0.07, lean = min(room, max(0, room + (carried.finger.x - area.midX) * 0.2))
            ChooserRow(row: carried.row, isTight: look.isTight, tick: {}, open: {})
                .frame(width: area.width - room)
                .shadow(color: .black.opacity(0.8), radius: 12, y: 8)
                .alignmentGuide(.top) { $0.height * 0.12 }
                .offset(x: area.minX + lean, y: carried.finger.y)
                .allowsHitTesting(false)
                .transition(.opacity)
        }
    }

    @ViewBuilder private var overTheRows: some View {
        if let shelves, let carried, let folders = actions.folders {
            ChooserShelves(folders: folders.folders, layout: shelves, finger: carried.finger.y - area.minY, isMoved: carried.isMoved,
                           here: folders.place(carried.routineID))
        } else if let naming {
            VStack(alignment: .trailing, spacing: 12) {
                NewFolderField { put(naming, .new($0)) }
                Button { self.naming = nil } label: {
                    Text(WorkoutLogCopy.cancel)
                        .font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.muted)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("chooser.shelf.cancel")
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private var rows: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ChooserNotices(model: model, look: look, search: search)
                    ForEach(model.groups) { group in
                        let isOpen = !search.isEmpty || actions.isOpen(group.id)
                        // What stands above the folders has no heading to fold.
                        if !group.title.isEmpty {
                            ChooserHeading(group: group, isOpen: isOpen) { actions.toggle(group.id) }.modifier(ChooserPlace(spot: .heading(group.id), places: places))
                        }
                        if let empty = group.empty {
                            XPForecastNoPastSessions(message: empty)
                        } else if isOpen || group.title.isEmpty {
                            ForEach(group.rows) { row in
                                ChooserRow(row: row, isTight: look.isTight,
                                           tick: { choose { actions.tick(row.id) } },
                                           open: { choose { actions.open(row) } },
                                           openSmith: { choose { smithRoute?.open() } })
                                    .gesture(hold(row))
                                    .modifier(ChooserPlace(spot: .row(row.id), places: places))
                            }
                        }
                    }
                }
                .padding(.bottom, 12 + foot)
                .coordinateSpace(.named(ChooserPlaces.space))
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { places.length = $0 }
                .id(ChooserSpot.top)
            }
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { places.window = $0 }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(ChooserHold.space)) } action: { area = $0 }
            .opacity(carried == nil && naming == nil ? 1 : 0)
            .overlay { overTheRows }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .task(id: look.found) {
                guard let pick = look.found.map(ChooserSpot.row) else { return }
                await places.wait(for: pick)
                guard !Task.isCancelled else { return }
                reader.scrollTo(pick, anchor: .center)
            }
            // The planned one is in sight from the first, and nothing moves under a finger after.
            .task(id: model.opensAt) {
                guard let pick = model.opensAt.map(ChooserSpot.row) else { return }
                // Coming back from full-screen search must not jump back to today's suggestion.
                if actions.find != nil, places.openedAt == pick || look.found != nil { return }
                await places.wait(for: pick)
                guard !Task.isCancelled else { return }
                let head = ChooserOpening.head(for: pick, among: places.spots, window: places.window)
                let short = ChooserOpening.short(of: head, among: places.spots, window: places.window, length: places.length - foot)
                if short != foot {
                    foot = short
                    // The room has to be there before the list can stand on it.
                    try? await Task.sleep(for: .milliseconds(30))
                }
                guard !Task.isCancelled else { return }
                places.openedAt = pick
                reader.scrollTo(head ?? .top, anchor: .top)
            }
        }
    }
}

/// What the list can be opened at.
private enum ChooserSpot: Hashable { case top, heading(String), row(ChooserPick) }

/// Where each heading and row stands from the list's top. It is not the view's own state, or every one of them would draw the list again.
@MainActor
private final class ChooserPlaces {
    nonisolated static let space = "chooser.rows"
    var openedAt: ChooserSpot?
    var spots: [ChooserSpot: ClosedRange<CGFloat>] = [:]
    /// What is in sight of the list at a time, and the whole of it.
    var window: CGFloat = 0, length: CGFloat = 0

    /// The rows come a moment before their places do. One in a folder that is shut has none.
    func wait(for spot: ChooserSpot) async {
        for _ in 0..<25 where spots[spot] == nil || window == 0 { try? await Task.sleep(for: .milliseconds(10)) }
    }
}

private struct ChooserPlace: ViewModifier {
    let spot: ChooserSpot
    let places: ChooserPlaces

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: ClosedRange<CGFloat>.self) { proxy in
                let frame = proxy.frame(in: .named(ChooserPlaces.space))
                return frame.minY...frame.maxY
            } action: { places.spots[spot] = $0 }
            .onDisappear { places.spots[spot] = nil }
            .id(spot)
    }
}

/// What it is for, New routine, and the way back where there is one.
struct ChooserHeader: View {
    let words: String
    var isBusy = false
    /// Nil with no list of exercises to make one from.
    let make: (() -> Void)?
    var back: (() -> Void)?

    @Environment(\.shellLayout) private var shellLayout

    var body: some View {
        HStack(spacing: 4) {
            if let back { RoutineBackButton(action: back, identifier: "chooser.back").disabled(isBusy) }
            Text(words).font(IronroadStyle.gameFont(size: 22)).foregroundStyle(IronroadStyle.cream)
                .lineLimit(1).minimumScaleFactor(0.8)
                .accessibilityIdentifier("chooser.for")
            Spacer(minLength: 8)
            if let make { NewRoutineButton(make: make) }
        }
        // The way back is touched above and below it as well.
        .frame(height: shellLayout.chooserLine)
    }
}

/// "+ New routine", or the + alone where a line has no room for more.
struct NewRoutineButton: View {
    var isShort = false
    let make: () -> Void

    var body: some View {
        Button(action: make) {
            HStack(spacing: 8) {
                TrainPlus().stroke(IronroadStyle.figure, lineWidth: 2.5).frame(width: 13, height: 13)
                if !isShort { Text(WorkoutLogCopy.anotherRoutine).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.cream).fixedSize() }
            }
            .padding(.horizontal, 11)
            .frame(height: 36)
            .background {
                let shape = RoundedRectangle(cornerRadius: 8)
                shape.fill(TrainPalette.quiet).overlay { shape.strokeBorder(TrainPalette.quietEdge) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("chooser.new")
    }
}

/// The search over routines and past sessions, and the button that reads them again.
struct ChooserSearch: View {
    @Binding var search: String
    let look: ChooserLook
    let focus: FocusState<Bool>.Binding
    var height: CGFloat = 40
    var find: (() -> Void)? = nil
    let refresh: () -> Void

    private var glass: some View {
        TrainGlass().stroke(IronroadStyle.header, lineWidth: 2.5).frame(width: 17, height: 17)
    }

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if let find {
                    Button(action: find) {
                        HStack(spacing: 8) {
                            glass
                            Text(ChooserCopy.search(withPast: look.hasPast))
                                .font(IronroadStyle.font(.body, size: 20))
                                .foregroundStyle(IronroadStyle.muted)
                                .lineLimit(1).minimumScaleFactor(0.75)
                        }
                        .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("chooser.find")
                } else {
                    HStack(spacing: 8) {
                        glass
                        TextField(ChooserCopy.search(withPast: look.hasPast), text: $search)
                            .font(IronroadStyle.font(.body, size: 20))
                            .foregroundStyle(IronroadStyle.cream)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused(focus)
                            .accessibilityIdentifier("chooser.search")
                    }
                }
            }
            .padding(.horizontal, 10)
            .frame(minHeight: height)
            .background(Color(hex: 0x1B160E), in: RoundedRectangle(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).stroke(Color(hex: 0x4A3D2A), lineWidth: 1) }
            Button(action: refresh) {
                HStack(spacing: 6) {
                    TurningArrow(isTurning: look.isRefreshing)
                    if let readAt = look.readAt { Text(readAt.formatted(date: .omitted, time: .shortened)).font(IronroadStyle.font(.label, size: 15)) }
                }
                .foregroundStyle(IronroadStyle.muted)
                .padding(.horizontal, 10)
                .frame(minHeight: height)
                .background(IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).stroke(Color(hex: 0x4A3D2A), lineWidth: 1) }
            }
            .buttonStyle(.plain)
            .disabled(look.isRefreshing)
            .accessibilityIdentifier("chooser.refresh")
        }
    }
}

/// What the list says of itself above the rows, and that a search found nothing.
struct ChooserNotices: View {
    let model: ChooserModel
    let look: ChooserLook
    let search: String

    var body: some View {
        if let notice = look.notice { XPForecastStateView(title: notice.title, message: notice.message, showsProgress: notice.isWaiting, retry: notice.retry) }
        // Nothing has been looked through until the first read is in.
        if model.groups.isEmpty, !search.isEmpty, look.notice?.isWaiting != true {
            Text(ChooserCopy.nothingFound(search, withPast: look.hasPast)).font(IronroadStyle.font(.body, size: 18)).foregroundStyle(IronroadStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 6)
                .accessibilityIdentifier("chooser.none")
        }
    }
}

/// START, or Add to Monday, and why it does nothing for what is ticked.
struct ChooserButton: View {
    let model: ChooserModel
    let isBusy: Bool
    let height: CGFloat
    let withTally: Bool
    let press: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            if !model.canPress, !model.ticked.isEmpty {
                Text(ChooserCopy.cannotRecord).font(IronroadStyle.font(.body, size: 17)).foregroundStyle(IronroadStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("chooser.cannot")
            }
            HStack(spacing: 8) {
                if withTally { ChooserTally(model: model, compact: true) }
                Button(model.button, action: press)
                    .buttonStyle(TrainStartButtonStyle(height: height, text: withTally ? 22 : 26))
                    .frame(width: withTally ? 94 : nil)
                    .opacity(model.canPress && !isBusy ? 1 : 0.45)
                    .disabled(!model.canPress || isBusy)
                    .accessibilityIdentifier("chooser.press")
            }
        }
    }
}

/// What the screen is told beside the rows themselves.
struct ChooserLook {
    struct Notice {
        let title: String, message: String
        var isWaiting = false
        var retry: (() -> Void)?
    }

    /// Off where the shell's own title has it.
    var hasHeader = true
    /// Past sessions are listed, and searched.
    var hasPast = true
    var readAt: Date?
    var isRefreshing = false
    /// Something chosen is being saved.
    var isBusy = false
    var updateWords: String?
    var notice: Notice?
    /// The column of an iPad, beside what is ticked.
    var isBeside = false
    /// A column so narrow that its rows are closer.
    var isTight = false
    var found: ChooserPick?
}

@MainActor
struct ChooserActions {
    var tick: (ChooserPick) -> Void
    var open: (ChooserModel.Row) -> Void
    var press: () -> Void
    var refresh: () -> Void
    var isOpen: (String) -> Bool
    var toggle: (String) -> Void
    /// Nil with no list of exercises to make one from.
    var make: (() -> Void)?
    var back: (() -> Void)?
    /// What a held routine can be dragged into. Nil where none can be moved.
    var folders: ChooserFolders?
    /// The phone opens search on its own page, leaving the list where it stood.
    var find: (() -> Void)?
}

/// What the ticked add, the levels they bring near, and the week with them in it.
struct ChooserTally: View {
    let model: ChooserModel
    var compact = false

    var body: some View {
        HStack(spacing: compact ? 4 : 12) {
            VStack(alignment: .leading, spacing: compact ? 0 : 3) {
                Text(ChooserCopy.selected).font(IronroadStyle.font(.label, size: compact ? 12 : 14)).tracking(compact ? 1 : 1.6).foregroundStyle(IronroadStyle.muted)
                HStack(alignment: .firstTextBaseline, spacing: compact ? 3 : 6) {
                    IronroadStyle.numberText(model.xp ?? "–", size: compact ? 22 : 32).foregroundStyle(IronroadStyle.levelUp)
                        .contentTransition(.numericText())
                        .animation(.easeOut(duration: 0.4), value: model.xp)
                    if model.xp != nil { Text("XP").font(IronroadStyle.font(.label, size: 15)).tracking(1.2).foregroundStyle(IronroadStyle.muted) }
                }
                // Its line is kept when there is nothing to say, or a tick would move the rows under the finger.
                // A stack, because an empty group has no frame to keep.
                ZStack(alignment: .leading) {
                    if !model.inReach.isEmpty {
                        reach
                    } else if model.notEstimated > 0 {
                        Text(ChooserCopy.notEstimated(model.notEstimated)).font(IronroadStyle.font(.body, size: 16)).foregroundStyle(IronroadStyle.lagging)
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                .frame(height: compact ? 20 : 24, alignment: .leading)
            }
            Spacer(minLength: 4)
            if let week = model.week {
                VStack(alignment: .trailing, spacing: compact ? 1 : 4) {
                    Text(model.weekHead).font(IronroadStyle.font(.label, size: compact ? 12 : 14)).tracking(compact ? 1 : 1.6).foregroundStyle(IronroadStyle.muted)
                    IronroadStyle.numberText(week, size: 17).foregroundStyle(IronroadStyle.cream)
                    if let kinetics = model.weekKinetics { XPForecastKinetics(text: kinetics, size: 16) }
                }
                .padding(.leading, compact ? 6 : 12)
                .overlay(alignment: .leading) { Rectangle().fill(Color(hex: 0x4A3D2A)).frame(width: 1) }
            }
        }
        .padding(.horizontal, compact ? 8 : 12)
        .padding(.vertical, compact ? 5 : 10)
        .background(IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10).strokeBorder(model.canPress ? IronroadStyle.figure : IronroadStyle.phoneBronze, lineWidth: 2)
        }
        .containerIdentifier("chooser.tally")
    }

    private var reach: some View {
        HStack(spacing: compact ? 4 : 10) {
            if !compact { Text(ChooserCopy.inReach).font(IronroadStyle.font(.body, size: 17)).foregroundStyle(IronroadStyle.muted) }
            ForEach(model.inReach, id: \.skill) { level in
                if let skill = Skill(rawValue: level.skill) {
                    HStack(spacing: 4) {
                        SkillIcon(skill: skill).frame(width: compact ? 17 : 22, height: compact ? 17 : 22)
                        IronroadStyle.numberText("\(level.to)", size: compact ? 16 : 20).font(IronroadStyle.gameFont(size: compact ? 16 : 20)).foregroundStyle(IronroadStyle.figure)
                    }
                    .fixedSize()
                }
            }
        }
        .accessibilityIdentifier("chooser.in-reach")
    }
}

/// What a refresh brought, under the search until it has been read.
struct ChooserUpdateLine: View {
    let words: String

    var body: some View {
        IronroadStyle.wordsText(words, size: 17).foregroundStyle(IronroadStyle.cream)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("chooser.update")
    }
}
