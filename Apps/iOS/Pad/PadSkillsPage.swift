import IronroadCore
import SwiftUI

/// Skills on iPad: all fifteen always in view, the chosen one beside them, and
/// its XP history or one lift's record beside that.
struct PadSkillsPage: View {
    @ObservedObject var grid: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var decayPause: PhoneDecayPauseStore
    let place: SkillsPlace
    /// The opening of the tab that `place` is asked about.
    let opening: UUID
    let xpFinalizationRevision: Int
    /// False while another page covers this one, which stays mounted.
    let isOpen: Bool
    let isPowerCardOpen: Bool
    let showPowerCard: () -> Void
    let refreshSkills: @MainActor () async -> Void

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.shellLayout) private var shellLayout
    @State private var movedByKey = false

    var body: some View {
        GeometryReader { proxy in
            #if DEBUG
            if let size = place.proofSize {
                let scale = min(1, proxy.size.width / size.width, (proxy.size.height - shellLayout.pageBottomMargin) / size.height)
                page(size).frame(width: size.width, height: size.height).scaleEffect(scale, anchor: .topLeading)
            } else { page(at: proxy.size) }
            #else
            page(at: proxy.size)
            #endif
        }
        .environment(\.skillsKeepsPlace, true)
        .background { keys }
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("pad.skills.screen")
        // The levels are read when the page opens and when the app comes back
        // to it, not for every skill chosen on it.
        .task(id: "\(settings.configurationVersion):\(isOpen):\(scenePhase == .active)") {
            guard isOpen, scenePhase == .active else { return }
            #if DEBUG
            if place.opensPowerCard { showPowerCard() }
            #endif
            await decayPause.refresh()
            await refreshSkills()
        }
        .task(id: decayPause.refreshDeadline) {
            guard let delay = decayPause.refreshDeadline?.timeIntervalSinceNow, delay > 0 else { return }
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard isOpen, scenePhase == .active else { return }
            await decayPause.refresh()
            await refreshSkills()
        }
        .task(id: reading) {
            guard isOpen, isConnected else { return }
            // Held arrow keys run past skills nobody means to read.
            if movedByKey {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                movedByKey = false
            }
            read(open.skill)
        }
    }

    /// The shell fades the last points of every page, so the panes stop short of them.
    private func page(at size: CGSize) -> some View {
        page(CGSize(width: size.width, height: max(0, size.height - shellLayout.pageBottomMargin)))
    }

    private func page(_ size: CGSize) -> some View {
        let layout = SkillsPageLayout(size: size)
        return Group {
            switch layout.arrangement {
            case .threeColumns, .gridBeside:
                HStack(spacing: layout.columnGap) {
                    gridColumn(layout).frame(width: layout.gridWidth)
                    if isConnected { columns(layout) } else { PadSkillsNotConnected() }
                }
            case .gridAbove:
                VStack(spacing: layout.columnGap) {
                    gridColumn(layout).frame(height: PadSkillsGrid.height(in: layout))
                    HStack(spacing: layout.columnGap) {
                        if isConnected { columns(layout) } else { PadSkillsNotConnected() }
                    }
                    .frame(maxHeight: .infinity)
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .overlayPreferenceValue(PadSkillsJoin.self) { join in
            if let join, layout.arrangement != .gridBeside { neck(join) }
        }
    }

    // MARK: - The columns

    private func gridColumn(_ layout: SkillsPageLayout) -> some View {
        PadSkillsGrid(grid: grid, layout: layout, chosen: isConnected ? open.skill : nil,
                      isPowerCardOpen: isPowerCardOpen, choose: { choose($0, byKey: false) },
                      showPowerCard: showPowerCard, refresh: refreshEverything)
    }

    @ViewBuilder
    private func columns(_ layout: SkillsPageLayout) -> some View {
        if let snapshot {
            if layout.arrangement == .gridBeside {
                PadDetailStack(path: place.overSkill(in: opening)) {
                    skillColumn(snapshot, layout: layout, isAlone: true).id(snapshot.skill)
                } destination: { route in
                    overSkill(route, snapshot: snapshot, layout: layout)
                }
            } else {
                skillColumn(snapshot, layout: layout, isAlone: false)
                    // Another skill starts from the top.
                    .id(snapshot.skill)
                    .frame(width: layout.skillWidth)
                PadDetailStack(path: place.pushed(in: opening)) {
                    record(open.record, snapshot: snapshot, layout: layout)
                } destination: { route in
                    SkillsDestination(route: route, place: place, settings: settings)
                }
                .id("\(snapshot.skill.rawValue):\(open.record.key)")
                .padding(.horizontal, layout.room == .roomy ? 18 : 13)
                .padding(.top, layout.room == .roomy ? 16 : 12)
                .padWorkPane(padding: 0)
                .clipShape(RoundedRectangle(cornerRadius: PadPanes.cornerRadius))
                .containerIdentifier("pad.skills.record")
            }
        }
    }

    private func skillColumn(_ snapshot: SkillSnapshot, layout: SkillsPageLayout, isAlone: Bool) -> some View {
        PadSkillsColumn(
            snapshot: snapshot, layout: layout, place: place, settings: settings, decayPause: decayPause,
            ledger: place.ledger(for: snapshot.skill, settings: settings),
            lifts: place.liftList(for: snapshot.skill, settings: settings),
            chosen: isAlone ? nil : open.record, show: { place.show($0, in: opening) },
            award: place.award(in: opening), refresh: refreshEverything)
    }

    @ViewBuilder
    private func record(_ record: SkillsOpen.Record, snapshot: SkillSnapshot, layout: SkillsPageLayout) -> some View {
        switch record {
        case .xpHistory:
            PadSkillsHistory(snapshot: snapshot, layout: layout, place: place, settings: settings,
                             ledger: place.ledger(for: snapshot.skill, settings: settings),
                             award: place.award(in: opening), refresh: refreshEverything)
        case .lift(let lift):
            PadSkillsLiftRecord(lift: latest(lift, of: snapshot.skill), skill: snapshot.skill, layout: layout,
                                history: place.liftHistory(of: lift, skill: snapshot.skill, settings: settings),
                                refresh: refreshEverything)
        }
    }

    @ViewBuilder
    private func overSkill(_ route: SkillsRoute, snapshot: SkillSnapshot, layout: SkillsPageLayout) -> some View {
        switch route {
        case .skill: EmptyView()
        case .xpHistory:
            record(.xpHistory, snapshot: snapshot, layout: layout)
                .phoneShellNavigationDepth(PhoneShellNavigationDepth.secondPush)
        case .lift(_, let lift):
            record(.lift(lift), snapshot: snapshot, layout: layout)
                .phoneShellNavigationDepth(PhoneShellNavigationDepth.secondPush)
        case .sets, .workout, .mindful: SkillsDestination(route: route, place: place, settings: settings)
        }
    }

    /// The chosen row's neck, across whatever stands between it and the record.
    private func neck(_ join: PadSkillsJoin.Row) -> some View {
        GeometryReader { proxy in
            let row = proxy[join.row], list = join.list.map { proxy[$0] } ?? row
            let record = proxy.size.width - recordWidth(proxy.size)
            // A row half scrolled away is no longer beside the record.
            if row.midY - PadPanes.neckHeight / 2 >= list.minY, row.midY + PadPanes.neckHeight / 2 <= list.maxY {
                Color.clear.frame(width: 0, height: PadPanes.neckHeight)
                    .overlay(alignment: .trailing) { PadNeck(edge: .trailing, gap: record - row.maxX) }
                    .position(x: row.maxX, y: row.midY)
            }
        }
        .allowsHitTesting(false)
    }

    private func recordWidth(_ size: CGSize) -> CGFloat {
        let layout = SkillsPageLayout(size: size)
        return layout.arrangement == .threeColumns
            ? size.width - layout.gridWidth - layout.skillWidth - 2 * layout.columnGap
            : size.width - layout.skillWidth - layout.columnGap
    }

    // MARK: - What is open

    private var open: SkillsOpen { place.open(in: opening) }
    private var snapshot: SkillSnapshot? { grid.snapshots.first { $0.skill == open.skill } }
    private var isConnected: Bool {
        settings.configuration != nil && !SkillsAPIError.isNotConfiguredMessage(grid.errorMessage)
    }

    /// The lift as last read, since the one chosen may have been read before a workout.
    private func latest(_ lift: LiftRecordPayload, of skill: Skill) -> LiftRecordPayload {
        place.liftList(for: skill, settings: settings).payload?.lifts.first { $0.key == lift.key } ?? lift
    }

    private func choose(_ skill: Skill, byKey: Bool) {
        guard skill != open.skill else { return }
        movedByKey = byKey
        place.choose(skill, in: opening)
    }

    // MARK: - Reading

    private var reading: String {
        "\(settings.configurationVersion):\(open.skill.rawValue):\(isOpen && isConnected):\(xpFinalizationRevision)"
    }

    /// Not tied to the page, so a skill passed over still finishes its read and
    /// coming back to it finds the rows there.
    private func read(_ skill: Skill) {
        let ledger = place.ledger(for: skill, settings: settings)
        let lifts = place.liftList(for: skill, settings: settings)
        Task { await ledger.refresh() }
        if skill.isLifting { Task { await lifts.refresh() } }
    }

    private func refreshEverything() async {
        await refreshSkills()
        await decayPause.refresh()
        guard isConnected else { return }
        let open = open
        await place.ledger(for: open.skill, settings: settings).refresh()
        if open.skill.isLifting { await place.liftList(for: open.skill, settings: settings).refresh() }
        if case .lift(let lift) = open.record {
            await place.liftHistory(of: lift, skill: open.skill, settings: settings).refresh()
        }
    }

    // MARK: - Keyboard

    /// The names are the ones iPadOS lists while Command is held.
    @ViewBuilder
    private var keys: some View {
        if isOpen {
            ZStack {
                Button("Refresh") { Task { await refreshEverything() } }.keyboardShortcut("r")
                if isConnected {
                    Button("Skill to the left") { move(.left) }.keyboardShortcut(.leftArrow, modifiers: [])
                    Button("Skill to the right") { move(.right) }.keyboardShortcut(.rightArrow, modifiers: [])
                    Button("Skill above") { move(.up) }.keyboardShortcut(.upArrow, modifiers: [])
                    Button("Skill below") { move(.down) }.keyboardShortcut(.downArrow, modifiers: [])
                    Button("Back") { back() }.keyboardShortcut("[")
                }
            }
            .opacity(0)
            .allowsHitTesting(false)
        }
    }

    private func move(_ move: SkillsPageLayout.Move) {
        let skills = grid.snapshots.map(\.skill)
        guard let index = skills.firstIndex(of: open.skill),
              let next = SkillsPageLayout.neighbour(of: index, move, tilesPerRow: shown.tilesPerRow, count: skills.count)
        else { return }
        choose(skills[next], byKey: true)
    }

    /// The keys stand outside the page's own measuring, so they work its size out.
    private var shown: SkillsPageLayout {
        SkillsPageLayout(size: CGSize(width: shellLayout.panel.width - 2 * shellLayout.contentPadding,
            height: shellLayout.panel.height - shellLayout.titleTopPadding - shellLayout.titleHeight
                - shellLayout.contentPadding - shellLayout.pageBottomMargin))
    }

    private func back() {
        let pages = shown.arrangement == .gridBeside ? place.overSkill(in: opening) : place.pushed(in: opening)
        guard !pages.wrappedValue.isEmpty else { return }
        pages.wrappedValue.removeLast()
    }
}

/// The row whose contents stand in the record's column.
struct PadSkillsJoin: PreferenceKey {
    struct Row {
        let row: Anchor<CGRect>
        /// The list the row scrolls in, or nil for one that stands still.
        var list: Anchor<CGRect>?
    }

    static let defaultValue: Row? = nil
    static func reduce(value: inout Row?, nextValue: () -> Row?) { value = nextValue() ?? value }
}

/// Fifteen skills, the Power level over them and their total under them.
struct PadSkillsGrid: View {
    @ObservedObject var grid: SkillGridViewModel
    let layout: SkillsPageLayout
    let chosen: Skill?
    let isPowerCardOpen: Bool
    let choose: (Skill) -> Void
    let showPowerCard: () -> Void
    let refresh: @MainActor () async -> Void

    static func height(in layout: SkillsPageLayout) -> CGFloat {
        let rows = CGFloat(SkillsPageLayout.skillCount / layout.tilesPerRow)
        return SkillsPageLayout.powerRowHeight + 8 + rows * layout.tile.height + (rows - 1) * SkillsPageLayout.tileGap
            + SkillsPageLayout.tileGap + layout.totalHeight
    }

    var body: some View {
        // It scrolls only in a very short window, and everywhere for a pull to refresh.
        ScrollView {
            VStack(spacing: 0) {
                powerRow.padding(.bottom, 8)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: SkillsPageLayout.tileGap),
                                         count: layout.tilesPerRow), spacing: SkillsPageLayout.tileGap) {
                    ForEach(grid.snapshots) { snapshot in
                        Button { choose(snapshot.skill) } label: {
                            PadSkillTile(snapshot: snapshot, layout: layout, isChosen: snapshot.skill == chosen)
                        }
                        .buttonStyle(.plain)
                        .padHover(cornerRadius: 6)
                        .accessibilityIdentifier("pad.skills.\(snapshot.skill.rawValue)")
                    }
                }
                .padding(.bottom, SkillsPageLayout.tileGap)
                Text("Total level: \(grid.totalLevel)")
                    .font(IronroadStyle.gameFont(size: layout.room == .roomy ? 18 : 16))
                    .foregroundStyle(IronroadStyle.figure)
                    .frame(maxWidth: .infinity).frame(height: layout.totalHeight)
                    .background(Color.black.opacity(0.24))
                    .overlay(alignment: .top) { Rectangle().fill(IronroadStyle.muted.opacity(0.45)).frame(height: 1) }
                    .accessibilityIdentifier("pad.skills.total-level")
            }
        }
        .contentMargins(.bottom, 0, for: .scrollContent)
        .scrollIndicators(.hidden)
        .refreshable { await refresh() }
    }

    private var powerRow: some View {
        HStack(spacing: 6) {
            if let pet = grid.activePet { PhoneActivePetBadge(skill: pet) }
            Button(action: showPowerCard) {
                Text("Power level \(grid.fitnessLevel)")
                    .font(IronroadStyle.gameFont(size: layout.room == .roomy ? 24 : 22))
                    .foregroundStyle(IronroadStyle.figure)
                    .padding(.horizontal, isPowerCardOpen ? 12 : 0)
                    .frame(height: SkillsPageLayout.powerRowHeight)
                    // A finger's height, over the gaps above and below the words.
                    .contentShape(Rectangle().inset(by: -6))
            }
            .buttonStyle(.plain)
            .padHover()
            .padChosen(isPowerCardOpen, joins: .bottom, gap: 8)
            // The card is centred under what it is anchored to, and must not
            // hang over the rail when the words stand at the page's own edge.
            .frame(minWidth: PhoneFitnessGuide.padWidth, alignment: isAcross ? .leading : .center)
            .fitnessAnchor("skills")
            .accessibilityIdentifier("pad.skills.power-level")
        }
        .frame(maxWidth: .infinity, alignment: isAcross ? .leading : .center)
        .frame(height: SkillsPageLayout.powerRowHeight)
        // The neck runs down over the tiles.
        .zIndex(1)
    }

    private var isAcross: Bool { layout.arrangement == .gridAbove }
}

/// One skill: its name, its picture and its level over its progress.
private struct PadSkillTile: View {
    let snapshot: SkillSnapshot
    let layout: SkillsPageLayout
    let isChosen: Bool

    var body: some View {
        Text(snapshot.skill.displayName)
            .font(IronroadStyle.gameFont(size: layout.tileName))
            .foregroundStyle(IronroadStyle.figure)
            .lineLimit(1).minimumScaleFactor(0.8)
            .padding(.leading, snapshot.decayWarning == nil ? 0 : 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .padding(.horizontal, 9).padding(.top, 7)
            .overlay(alignment: .bottom) {
                HStack(alignment: .bottom, spacing: 0) {
                    SkillIcon(skill: snapshot.skill).frame(width: layout.tileIcon, height: layout.tileIcon)
                    Spacer(minLength: 0)
                    StackedLevel(current: snapshot.displayedCurrentLevel, base: snapshot.level, size: layout.tileLevel)
                        .frame(width: layout.tileLevel * 2.15, height: layout.tileLevel * 1.95)
                }
                .padding(.leading, 9).padding(.trailing, 5).padding(.bottom, layout.tile.height > 110 ? 16 : 8)
            }
            .frame(height: layout.tile.height)
            .modifier(PhonePanelCell())
            .overlay(alignment: .bottom) {
                SkillProgressBar(progress: snapshot.progress, isDecaying: snapshot.isDecaying, height: 3, showsTrack: false)
                    .padding(.horizontal, 2).padding(.bottom, 1)
            }
            .overlay(alignment: .bottomTrailing) {
                if snapshot.hasPet {
                    PixelIcon(rows: InterfacePixelArt.pet).frame(width: 12, height: 12).padding(6)
                }
            }
            .overlay(alignment: .topLeading) {
                if snapshot.decayWarning != nil { PhoneSkillDecayArrow().padding(6) }
            }
            .contentShape(Rectangle())
            .padChosen(isChosen, cornerRadius: 6)
    }
}

/// The page with no server to read: the fifteen skills, and one panel in place
/// of the columns, which would each say the same thing.
private struct PadSkillsNotConnected: View {
    var body: some View {
        GeometryReader { proxy in
            PhoneConnectPrompt()
                .frame(width: min(320, proxy.size.width - 32))
                .position(x: proxy.size.width / 2, y: proxy.size.height * 0.58)
        }
        .background { PadGateBackdrop(isDimmed: true) }
        .clipShape(RoundedRectangle(cornerRadius: PadPanes.cornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: PadPanes.cornerRadius)
                .strokeBorder(PadPanes.outline, lineWidth: PadPanes.outlineWidth).allowsHitTesting(false)
        }
        .containerIdentifier("pad.skills.not-connected")
    }
}
