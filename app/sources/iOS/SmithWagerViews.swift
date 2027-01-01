import IronroadCore
import SwiftUI

struct SmithPage {
    enum Origin: String { case visitors = "Visitors", train = "Routines", week = "Week" }
    let id: String
    let origin: Origin
}

struct SmithRoute: Sendable {
    let wager: SmithWager
    let onHome: Bool
    let clock: @MainActor @Sendable () -> Date
    let open: @MainActor @Sendable () -> Void
    let hide: @MainActor @Sendable () async -> Void
    let refresh: @MainActor @Sendable () async -> Void

    @MainActor var now: Date { clock() }
}

extension EnvironmentValues {
    @Entry var smithRoute: SmithRoute?
}

struct ForecastRoutineTitle: View {
    let session: XPForecastSessionPayload
    let plan: XPForecastPlanPayload?
    let day: Date

    var body: some View {
        HStack(spacing: 5) {
            Text(session.title).font(IronroadStyle.font(.body, size: 23)).foregroundStyle(IronroadStyle.cream)
                .lineLimit(1).truncationMode(.tail)
            if let plan, plan.kind == .routine, plan.source != .deleted {
                SmithRoutineMark(routineID: plan.routineID, day: day)
            }
        }
    }
}

/// This button is a sibling of the row's selection control. It never ticks a
/// routine, and moving a session or changing its title cannot move the stake.
struct SmithRoutineMark: View {
    @Environment(\.smithRoute) private var route
    let routineID: String
    var day: Date?
    var open: (() -> Void)? = nil

    var body: some View {
        if let route, route.wager.routineID == routineID,
           route.wager.state == .accepted || (route.wager.state == .expired && route.wager.acceptedAt != nil) {
            TimelineView(.everyMinute) { _ in
                let now = route.now
                let left = route.wager.countdown(at: now)
                let expired = left == nil
                let late = !expired && (day.map { $0 >= route.wager.expiresAt } ?? false)
                let urgent = route.wager.expiresAt.timeIntervalSince(now) < 86_400
                Button {
                    if let open { open() } else { route.open() }
                } label: {
                    HStack(spacing: 2) {
                        Image("SmithCoin").resizable().scaledToFit().frame(width: 30, height: 30)
                            .saturation(expired ? 0.12 : 1)
                            .opacity(expired ? 0.33 : 1)
                            .shadow(color: .black.opacity(0.5), radius: 1, y: 1)
                        Text(late ? "After deadline" : (left ?? "Expired"))
                            .font(IronroadStyle.font(.number, size: late || expired ? 16 : 19))
                            .foregroundStyle(expired ? IronroadStyle.muted : Color(hex: late || urgent ? 0xEDA969 : 0xD6BB87))
                            .frame(maxWidth: late ? 55 : nil)
                            .fixedSize(horizontal: !late, vertical: true)
                    }
                    .padding(.trailing, 5)
                    .frame(minHeight: 40)
                    .contentShape(Rectangle())
                }
                .fixedSize()
                .buttonStyle(.plain)
                .accessibilityIdentifier("smith.pin.\(routineID)")
            }
        }
    }
}

private extension SmithWager {
    var statusLine: String {
        switch state {
        case .offered: "Offer"
        case .accepted: "Accepted"
        case .declined: "Silver kept"
        case .won: "\(gold.name) won"
        case .lost: "\(silver.name) lost"
        case .expired: acceptedAt == nil ? "Offer expired" : "Time up · Silver lost"
        }
    }

    var tint: Color {
        switch state {
        case .won, .accepted: IronroadStyle.progress
        case .lost, .expired: IronroadStyle.lagging
        default: IronroadStyle.cream
        }
    }

    var deadline: String {
        expiresAt.formatted(.dateTime.day().month(.abbreviated).hour().minute())
    }
}

/// Dismissing the Home link only hides this invitation on this player's device.
struct SmithVisitorCard: View {
    @Environment(\.smithRoute) private var route
    @GestureState private var drag: CGFloat = 0
    let home: Bool
    var isPad = false

    var body: some View {
        if let route, !home || route.onHome {
            let card = row(route)
                .stoneSurface(IronroadStyle.darkLabel, border: IronroadStyle.phoneBronze, cornerRadius: home ? 8 : 0, seed: 4_760)
            if home {
                card.offset(x: drag)
                    .modifier(VisitorReceipt(entry: .offer(route.wager.id), scrolls: true))
                    .simultaneousGesture(DragGesture(minimumDistance: 18)
                        .updating($drag) { value, offset, _ in
                            if abs(value.translation.width) > abs(value.translation.height) {
                                offset = value.translation.width
                            }
                        }
                        .onEnded { value in
                            if abs(value.translation.width) > max(70, abs(value.translation.height)) {
                                Task { await route.hide() }
                            }
                        })
            } else {
                card.modifier(VisitorReceipt(entry: .offer(route.wager.id), scrolls: !isPad))
            }
        }
    }

    private func row(_ route: SmithRoute) -> some View {
        let wager = route.wager
        return HStack(spacing: 0) {
            Button { route.open() } label: {
                HStack(spacing: 10) {
                    ItemArtwork(itemID: ItemID(rawValue: wager.gold.productID))
                        .frame(width: home ? 43 : 55, height: home ? 43 : 55)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Blacksmith's Wager").font(IronroadStyle.font(.title, size: home ? 21 : 23))
                            .foregroundStyle(IronroadStyle.figure)
                            .lineLimit(1).minimumScaleFactor(0.8)
                        if wager.state == .offered {
                            Text(home ? "Challenges › Visitors" : "\(wager.routineTitle) · Offer ends \(wager.deadline)")
                                .foregroundStyle(IronroadStyle.cream)
                        } else {
                            Text("\(wager.routineTitle) · \(wager.statusLine)").foregroundStyle(wager.tint)
                        }
                    }
                    .font(IronroadStyle.font(.body, size: 17))
                    .lineLimit(home ? 1 : nil)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    PhoneLinkChevron().foregroundStyle(IronroadStyle.header)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, home ? 7 : 10)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier(home ? "smith.home" : "smith.visitors")
            if home {
                Button { Task { await route.hide() } } label: {
                    Text("X").foregroundStyle(IronroadStyle.muted).font(IronroadStyle.font(.title))
                        .frame(width: 44, height: 50).contentShape(Rectangle())
                }
                .accessibilityIdentifier("smith.home.hide")
            }
        }
        .buttonStyle(.plain)
    }
}

/// The smith waits in Challenges for a goodbye. The expired coin stays on
/// the routine until the player closes this page, even across a relaunch.
struct SmithFarewellScreen: View {
    let wager: SmithWager
    let confirmed: Bool
    let dismiss: () async -> Bool
    @State private var saving = false
    @State private var failed = false

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image("SmithForge").resizable().scaledToFit()
                    .saturation(0.55)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(spacing: 6) {
                    Text("Wager expired")
                        .font(IronroadStyle.font(.title, size: 32))
                        .foregroundStyle(IronroadStyle.figure)
                    Text("\(wager.routineTitle) · \(wager.deadline)")
                        .font(IronroadStyle.font(.body, size: 19))
                        .foregroundStyle(IronroadStyle.muted)
                }
                Text("“I can’t stand here all day. See you next time.”")
                    .font(IronroadStyle.font(.body, size: 25))
                Text(confirmed ? "The smith kept your \(wager.silver.name)." : "Sync to check the result.")
                    .font(IronroadStyle.font(.body, size: 19))
                    .foregroundStyle(IronroadStyle.muted)
                if failed {
                    Text("Couldn’t save. Try again.")
                        .font(IronroadStyle.font(.body, size: 18))
                        .foregroundStyle(IronroadStyle.lagging)
                }
                Button {
                    guard !saving else { return }
                    saving = true
                    Task {
                        failed = !(await dismiss())
                        saving = false
                    }
                } label: {
                    Text("UNTIL NEXT TIME")
                        .font(IronroadStyle.font(.link, size: 23))
                        .foregroundStyle(IronroadStyle.figure)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .stoneSurface(Color(hex: 0x774E2B), border: IronroadStyle.phoneBronze, cornerRadius: 8, seed: 4_765)
                }
                .buttonStyle(.plain)
                .disabled(saving)
                .accessibilityIdentifier("smith.farewell.done")
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(IronroadStyle.cream)
            .padding(18)
            .frame(maxWidth: 500)
            .frame(maxWidth: .infinity)
        }
        .background(IronroadStyle.background)
    }
}

/// A detail page inside Challenges. The shell stays in place throughout.
struct SmithWagerScreen: View {
    private enum Step { case comparison, targets, confirm }

    let wager: SmithWager
    let origin: SmithPage.Origin
    let store: PhoneRandomEventStore
    let leave: (SmithPage.Origin) -> Void
    let openRoutine: (() -> Void)?
    @State private var step = Step.comparison
    @State private var sending = false
    @State private var failed = false

    private var offered: Bool { wager.state == .offered }
    private var accepted: Bool { wager.state == .accepted }

    var body: some View {
        VStack(spacing: 0) {
            navigation
            ScrollView {
                VStack(spacing: 16) {
                    switch step {
                    case .comparison: comparison
                    case .targets: targets
                    case .confirm: confirmation
                    }
                    if failed {
                        Text("Couldn't confirm with the smith. Refresh and try again.")
                            .font(IronroadStyle.font(.body, size: 18)).foregroundStyle(IronroadStyle.lagging)
                    }
                }
                .padding(.bottom, 26)
            }
            .id(step)
            .refreshable { await store.refresh() }
        }
        .padding(.horizontal, 15)
        .multilineTextAlignment(.center)
        .font(IronroadStyle.font(.body, size: 21))
        .foregroundStyle(IronroadStyle.cream)
        .frame(maxWidth: 510)
        .frame(maxWidth: .infinity)
        .background(IronroadStyle.background)
        .disabled(sending)
        .onChange(of: wager.state) {
            failed = false
            step = .comparison
        }
    }

    private func back() {
        failed = false
        switch step {
        case .comparison: leave(origin)
        case .targets: step = .comparison
        case .confirm: step = .targets
        }
    }

    private var navigation: some View {
        HStack(spacing: 8) {
            Button(action: back) {
                HStack(spacing: 6) {
                    PhoneLinkChevron().rotationEffect(.degrees(180))
                    Text(step == .comparison ? origin.rawValue : step == .targets ? "Wager" : "Targets")
                }
                .fixedSize()
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("smith.back")
            .swipesBack(back)
            Spacer(minLength: 0)
            Text(offered ? "Offer ends \(wager.deadline)" : accepted ? "By \(wager.deadline)" : wager.statusLine)
                .font(IronroadStyle.font(.body, size: 17))
                .foregroundStyle(offered ? IronroadStyle.muted : wager.tint)
                .multilineTextAlignment(.trailing)
        }
    }

    @ViewBuilder private var comparison: some View {
        Color.clear.frame(height: 94)
            .background { Image("SmithForge").resizable().scaledToFill() }
            .clipped()
            .overlay {
                LinearGradient(colors: [.clear, .black.opacity(0.78)], startPoint: .center, endPoint: .bottom)
            }
            .overlay(alignment: .bottom) {
                Text("The Blacksmith's Wager")
                    .font(IronroadStyle.font(.title, size: 29))
                    .foregroundStyle(Color(hex: 0xFFF1B0))
                    .shadow(color: .black, radius: 2, y: 2)
                    .padding(.bottom, 7)
            }
            .clipShape(RoundedRectangle(cornerRadius: 7))
        armour
        VStack(spacing: 0) {
            stat("Lifting XP", wager.silver.bonusPercent, wager.gold.bonusPercent, bonus: true)
            divider
            stat("Workouts", wager.silver.workouts, wager.gold.workouts)
            divider
            stat("Repair", wager.silver.repairCost, wager.gold.repairCost, cost: true)
        }
        .padding(.vertical, 4)
        .stoneSurface(IronroadStyle.darkLabel, border: IronroadStyle.phoneBronze, cornerRadius: 8, seed: 4_762)
        if accepted {
            Text("Wager accepted").foregroundStyle(IronroadStyle.progress)
        } else if let matched = wager.matched {
            Text("\(wager.routineTitle) · \(matched) of \(wager.targets.count) targets hit")
        }
        if offered || accepted {
            action(offered ? "REVIEW WAGER" : "\(wager.routineTitle) targets") { step = .targets }
        } else {
            action("VISITORS") { leave(.visitors) }
        }
    }

    private var armour: some View {
        HStack(spacing: 0) {
            item(wager.silver, gold: false)
            item(wager.gold, gold: true)
        }
        .overlay { PhoneLinkChevron().foregroundStyle(IronroadStyle.muted) }
    }

    private func item(_ gear: SmithGear, gold: Bool) -> some View {
        VStack(spacing: 5) {
            ItemArtwork(itemID: ItemID(rawValue: gear.productID))
                .frame(height: 105)
                .shadow(color: gold ? IronroadStyle.phoneBronze.opacity(0.65) : .black, radius: gold ? 14 : 6)
            Text(gear.name).foregroundStyle(gold ? IronroadStyle.figure : IronroadStyle.cream)
        }
        .frame(maxWidth: .infinity)
    }

    private var divider: some View {
        Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.45)).frame(height: 1).padding(.horizontal, 14)
    }

    private func stat(_ title: String, _ before: Int, _ after: Int, bonus: Bool = false, cost: Bool = false) -> some View {
        let better = cost ? after < before : after > before
        let colour = before == after ? IronroadStyle.cream : better ? IronroadStyle.progress : IronroadStyle.lagging
        return HStack(spacing: 0) {
            number(before, bonus: bonus, cost: cost)
            Text(title).font(IronroadStyle.font(.body, size: 18)).foregroundStyle(IronroadStyle.muted)
                .frame(width: 90)
            number(after, bonus: bonus, cost: cost).foregroundStyle(colour)
        }
        .padding(.vertical, 11)
    }

    private func number(_ value: Int, bonus: Bool, cost: Bool) -> some View {
        HStack(spacing: 4) {
            if cost { KineticCoin().frame(width: 19, height: 19) }
            Text(bonus ? "+\(value)%" : String(value)).font(IronroadStyle.font(.number, size: 24))
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var targets: some View {
        IronroadStyle.wordsText("\(wager.routineTitle) · Hit \(wager.required) of \(wager.targets.count)", size: 26)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(IronroadStyle.figure)
        VStack(spacing: 0) {
            HStack {
                Text("Total reps").frame(maxWidth: .infinity, alignment: .leading)
                Text("Usual").frame(width: 49)
                Text("Target").frame(width: 49)
            }
            .font(IronroadStyle.font(.body, size: 17)).foregroundStyle(IronroadStyle.muted)
            .padding(.vertical, 10)
            ForEach(wager.targets, id: \.templateID) { target in
                divider
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(target.title).multilineTextAlignment(.leading)
                        IronroadStyle.numberText("\(target.sets) sets · \(KilogramCopy.liftedKilograms(target.weightKilograms))", size: 17)
                            .foregroundStyle(IronroadStyle.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(String(target.usual)).frame(width: 49)
                    Text(String(target.target)).foregroundStyle(IronroadStyle.figure).frame(width: 49)
                }
                .padding(.vertical, 9)
            }
        }
        .padding(.horizontal, 12)
        .stoneSurface(IronroadStyle.darkLabel, border: IronroadStyle.phoneBronze, cornerRadius: 8, seed: 4_763)
        Text("Only the first working sets at these weights count.")
            .font(IronroadStyle.font(.body, size: 18)).foregroundStyle(IronroadStyle.muted)
        if offered {
            HStack(spacing: 10) {
                action("KEEP SILVER", secondary: true) { decide(false) }
                action("RISK SILVER") { step = .confirm }
            }
        } else if let openRoutine {
            action("See \(wager.routineTitle)", run: openRoutine)
        } else {
            action("BACK TO WAGER") { step = .comparison }
        }
    }

    @ViewBuilder private var confirmation: some View {
        armour
        Text("Risk your \(wager.silver.name)?")
            .font(IronroadStyle.font(.title, size: 27)).foregroundStyle(IronroadStyle.figure)
        Text("Hit \(wager.required) targets in your next \(wager.routineTitle) within 7 days to win the \(wager.gold.name).")
        Text("Miss the targets or deadline and you lose the silver.")
            .foregroundStyle(IronroadStyle.lagging)
        action(sending ? "WAITING…" : "CONFIRM WAGER") { decide(true) }
        Button {
            step = .targets
            failed = false
        } label: {
            Text("Cancel")
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(sending)
    }

    private func action(_ label: String, secondary: Bool = false, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            IronroadStyle.wordsText(label, size: 22)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(secondary ? IronroadStyle.cream : IronroadStyle.figure)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, minHeight: 51)
                .stoneSurface(secondary ? IronroadStyle.darkLabel : Color(hex: 0x774E2B),
                              border: secondary ? IronroadStyle.phoneBronze : IronroadStyle.figure,
                              cornerRadius: 8, seed: 4_764)
        }
        .buttonStyle(.plain)
    }

    private func decide(_ accept: Bool) {
        guard offered, !sending else { return }
        sending = true
        failed = false
        Task {
            let saved = await store.answerSmith(wager.id, accept: accept)
            sending = false
            failed = !saved && store.smithWager?.state == .offered
        }
    }
}
