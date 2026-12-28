import IronroadCore
import SwiftUI

/// "Your routines", always open beside the week on iPad. Tick and Add, or drag
/// one onto a day. A routine opens in full in the same pane, over the list.
struct PadPlanRoutines: View {
    @Bindable var store: XPForecastPhoneStore
    @Bindable var plan: PlanPlace
    let layout: PlanPageLayout
    let isLit: Bool
    let isSearching: FocusState<Bool>.Binding
    let add: () -> Void
    /// How much of the list the on-screen keyboard covers.
    @State private var keyboardRoom: CGFloat = 0

    private var day: Date { store.dayToPlan }

    private var columnWidth: CGFloat {
        let inside = layout.routines.width - 30
        return columns == 1 ? inside : (inside - 18) / 2
    }

    private var columns: Int { layout.routines.width - 30 >= PlanPageLayout.twoColumnWidth ? 2 : 1 }

    var body: some View {
        ZStack {
            // It stays under a routine that is open, and keeps its place there.
            list
                .opacity(plan.routinePage == nil ? 1 : 0)
                .allowsHitTesting(plan.routinePage == nil)
            if let page = plan.routinePage {
                XPForecastRoutineScreen(store: store, page: page, day: day, back: { plan.routinePage = nil }) {
                    plan.take(page, in: store)
                }
                .id(page)
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 13)
        .background(Color(hex: 0x0A0906).opacity(0.34), in: RoundedRectangle(cornerRadius: 9))
        .overlay {
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(isLit ? IronroadStyle.figure : IronroadStyle.muted.opacity(0.38), lineWidth: isLit ? 2 : 1)
                .allowsHitTesting(false)
        }
        .containerIdentifier("pad.plan.routines")
        .task(id: Reading(day: day, asOf: store.week?.asOf, connection: store.connection)) { await read() }
    }

    /// What asks for the estimates again: another day, or a plan that has changed.
    private struct Reading: Equatable {
        let day: Date
        let asOf: Date?
        let connection: XPForecastPhoneStore.Connection?
    }

    /// The server works out every routine for the day it is asked about, so a
    /// player going from day to day is waited for. What was read stays until then.
    private func read() async {
        if store.library != nil { try? await Task.sleep(for: .seconds(0.5)) }
        guard !Task.isCancelled else { return }
        let day = day
        // Not this task: the next day chosen would take an answer half read with it.
        await Task { await store.loadLibrary(for: day, refresh: false) }.value
    }

    private var list: some View {
        let isBeside = layout.isBeside
        let head = isBeside ? AnyLayout(VStackLayout(alignment: .leading, spacing: 11)) : AnyLayout(HStackLayout(spacing: 18))
        return VStack(alignment: .leading, spacing: 11) {
            head {
                VStack(alignment: .leading, spacing: 2) {
                    Text(XPForecastPlanText.addTo(store.selectedTile?.day.start ?? day, in: store.calendar))
                        .font(IronroadStyle.font(.body, size: PadPanes.Size.caption)).tracking(1).foregroundStyle(IronroadStyle.muted)
                        // A day that is over takes nothing more.
                        .opacity(store.selectedTile?.canPlan == false ? 0 : 1)
                    Text("Your routines").font(IronroadStyle.gameFont(size: PadPanes.Size.cardTitle)).foregroundStyle(IronroadStyle.figure)
                }
                .lineLimit(1)
                .fixedSize()
                XPForecastPickerTally(store: store, day: day)
                    .frame(maxWidth: isBeside ? .infinity : 400)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            HStack(spacing: 8) {
                XPForecastPickerSearch(store: store, search: $plan.search, day: day, height: 44, focus: isSearching)
                if !isBeside { addButton.frame(width: 130, height: 44) }
            }
            if store.updateWords != nil { XPForecastUpdateLine(store: store) }
            folders
            if isBeside { addButton.frame(height: 50) }
        }
    }

    private var addButton: some View {
        PadPlanButton(title: "Add", isPrimary: true,
                      enabled: store.hasPicked && !store.isSaving && store.selectedTile?.canPlan == true, action: add)
            .accessibilityIdentifier("phone.forecast.picker.add")
    }

    @ViewBuilder
    private var folders: some View {
        if let library = store.library {
            let groups = store.pickGroups(matching: plan.search)
            GeometryReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        XPForecastLibraryNotice(library: library)
                        // Nothing has been looked through until the first read is in.
                        if groups.isEmpty, !plan.search.isEmpty, library.fetchedAt != nil {
                            Text("No routine\(store.pastSessions == nil ? "" : " or past session") has \u{201C}\(plan.search)\u{201D} in its name")
                                .font(IronroadStyle.font(.body, size: PadPanes.Size.small)).foregroundStyle(IronroadStyle.muted)
                                .padding(.vertical, 6)
                                .accessibilityIdentifier("pad.plan.routines.none")
                        } else if columns == 1 {
                            column(groups)
                        } else {
                            // By everything that is in them: opening one, or a search, moves no other.
                            let sides = PlanFolders.columns(store.pickGroups(matching: "").map { ($0.key, $0.rows.count) })
                            HStack(alignment: .top, spacing: 18) {
                                column(groups.filter { sides.left.contains($0.key) })
                                column(groups.filter { sides.right.contains($0.key) })
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.hidden)
                .contentMargins(.bottom, keyboardRoom, for: .scrollContent)
                // Putting it away would bring the list down again from under the finger.
                .scrollDismissesKeyboard(layout.coversDay ? .never : .immediately)
                .padKeyboardRoom($keyboardRoom)
                .refreshable { await Task { await store.loadLibrary(for: day, refresh: true) }.value }
                .onChange(of: library.folders.map(\.routines.count), initial: true) {
                    let all = store.pickGroups(matching: "")
                    plan.settleFolders(all.map { ($0.key, $0.rows.count) }, headings: all.count + (store.pastSessions == nil ? 1 : 0),
                                       height: proxy.size.height * CGFloat(columns))
                }
            }
        } else {
            XPForecastLibraryWait(store: store, day: day)
            Spacer(minLength: 0)
        }
    }

    private func column(_ groups: [XPForecastPickGroup]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(groups) { group in
                let isOpen = plan.isOpen(folder: group.key, in: store)
                XPForecastPickHeading(group: group, isOpen: isOpen) { plan.toggle(folder: group.key, in: store) }
                    .padHover()
                if let empty = group.empty {
                    XPForecastNoPastSessions(message: empty)
                } else if isOpen {
                    ForEach(group.rows) { row($0) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ pick: XPForecastPick) -> some View {
        let isLifted = plan.target != nil && plan.dragging.map { carries(pick, in: $0) } == true
        return XPForecastPickRow(store: store, plan: plan, pick: pick, measures: .pane(width: columnWidth))
            .padHover(cornerRadius: 8)
            .opacity(isLifted ? 0.38 : 1)
            .planDrag(drag(pick), plan: plan, store: store)
            .padding(.bottom, 4)
    }

    private func drag(_ pick: XPForecastPick) -> PlanDrag {
        switch pick.page {
        case .routine(let id): .routine(id, picked: store.pickedRoutineIDs, pickedPast: store.pickedPastSessionIDs)
        case .pastSession(let id): .pastSession(id, picked: store.pickedRoutineIDs, pickedPast: store.pickedPastSessionIDs)
        }
    }

    private func carries(_ pick: XPForecastPick, in drag: PlanDrag) -> Bool {
        switch pick.page {
        case .routine(let id): drag.carries(routineID: id)
        case .pastSession(let id): drag.carries(pastSessionID: id)
        }
    }
}
