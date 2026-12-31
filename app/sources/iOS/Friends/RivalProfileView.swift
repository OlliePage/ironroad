import IronroadCore
import SwiftUI
import UIKit

/// The same profile, with a private season only for the computer rival.
struct FriendProfileView: View {
    let store: FriendsStore
    let player: FriendsPresentation.Row
    var wide = false
    private enum Page: String { case levels = "Levels", gear = "Gear", season = "Season", settings = "Setup" }
    @State private var page = Page.levels

    var body: some View {
        VStack(spacing: wide ? 12 : 8) {
            FriendsHeading(player.name, size: wide ? PadPanes.Size.pageTitle : 22)
            if player.isRival {
                RivalWords("Your computer rival", colour: Color(hex: 0xE3C6F5))
            }
            HStack(spacing: 6) {
                tab(.levels)
                tab(.gear)
                if player.isRival {
                    tab(.season)
                    tab(.settings)
                }
            }
            if page == .levels {
                FriendLevelsGrid(levels: player.levels, columns: 3, name: wide ? PadPanes.Size.body : 16,
                                 level: wide ? PadPanes.Size.pageTitle : 28)
                FriendsTotalLine(total: player.levels.totalLevel, size: wide ? PadPanes.Size.body : 16, height: wide ? 32 : 24)
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        if page == .gear {
                            FriendGear(store: store, player: player)
                        } else if player.isRival, let profile = store.rival, let season = profile.season {
                            if page == .season {
                                RivalDiary(profile: profile, season: season)
                            } else {
                                RivalSettingsPanel(store: store)
                            }
                        }
                    }
                    .padding(2)
                }
                .id(page)
                .refreshable { await store.refreshPage() }
            }
        }
    }

    private func tab(_ target: Page) -> some View {
        Button(target.rawValue) { page = target }
            .buttonStyle(TrainQuietButtonStyle(height: 44, text: 18, colour: page == target ? IronroadStyle.figure : IronroadStyle.cream))
            .overlay { if page == target { RoundedRectangle(cornerRadius: 8).strokeBorder(IronroadStyle.figure) } }
            .accessibilityIdentifier("friends.profile.\(target.rawValue.lowercased())")
    }
}

private struct RivalWords: View {
    let text: String
    let colour: Color

    init(_ text: String, colour: Color = IronroadStyle.cream) {
        self.text = text
        self.colour = colour
    }

    var body: some View {
        IronroadStyle.wordsText(text, size: 18)
            .foregroundStyle(colour)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct PlumKnotStatus: View {
    let state: PlumKnotState
    let rival: String

    var body: some View {
        HStack(spacing: 12) {
            if state == .rival {
                RookWearingKnot()
                    .frame(width: 116, height: 116)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            RivalWords(state.message(rival: rival), colour: Color(hex: 0xE3C6F5))
                .frame(maxWidth: .infinity)
        }
        .padding(8)
        .modifier(PhonePanelCell())
    }
}

private struct FriendGear: View {
    let store: FriendsStore
    let player: FriendsPresentation.Row

    var body: some View {
        if let equipped = player.equipped {
            HStack(spacing: 8) {
                FriendFigure(wearer: player.figure)
                    .frame(maxWidth: 150, minHeight: 190, maxHeight: 330)
                VStack(spacing: 6) {
                    if equipped.isEmpty { RivalWords("No gear equipped") }
                    ForEach(equipped, id: \.self) { raw in
                        let item = ItemID(rawValue: raw)
                        HStack(spacing: 6) {
                            ItemArtwork(itemID: item, fit: .slot)
                                .frame(width: 40, height: 40)
                            IronroadStyle.wordsText(ItemCatalog.name(of: item), size: 17)
                                .foregroundStyle(IronroadStyle.cream)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(8)
                        .modifier(PhonePanelCell())
                    }
                }
            }
            if player.isYou { OutfitChoice(store: store) }
            if player.isRival, let profile = store.rival {
                let account = store.scope
                if profile.keepsakes?.plumKnot == .rival {
                    PlumKnotStatus(state: .rival, rival: profile.settings.name)
                }
                GearStakeForm(profile: profile, workoutID: nil) { request in
                    await store.wagerRival(request, account: account)
                }
                .id(account)
            }
        } else {
            RivalWords("This player keeps their gear private.")
        }
    }
}

/// Draw the actual wearer. Never substitute the signed-in player's wardrobe for a friend's.
private struct FriendFigure: View {
    let wearer: OwnBody
    @Environment(\.wardrobeReady) private var ready
    @State private var preview: (body: OwnBody, image: UIImage)?

    var body: some View {
        Group {
            if let preview, preview.body == wearer {
                Image(uiImage: preview.image).resizable().interpolation(.high).scaledToFit()
            } else {
                TravellerPortrait(traveller: wearer)
            }
        }
        .task(id: Subject(wearer: wearer, wardrobe: ready?.id)) {
            if preview?.body != wearer { await load() }
        }
    }

    private struct Subject: Equatable {
        let wearer: OwnBody
        let wardrobe: UUID?
    }

    private func load() async {
        let pose = "TrainRunPaused"
        if let resources = WardrobeSession.bundledResources {
            guard let cache = ready?.cache else { return }
            do {
                let address = try String(contentsOf: resources.origin, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
                guard let base = URL(string: address) else { return }
                let transport = try WardrobeCache.Transport(base: base, protocolClass: resources.protocolClass)
                let layers = try await cache.preview(pose, of: wearer, fetch: transport.fetch)
                guard !Task.isCancelled, let image = OwnBodyArt.shipped.figure(pose, of: wearer, layers: layers)?.drawings.first else { return }
                preview = (wearer, image)
            } catch { return }
        } else if let image = OwnBodyArt.shipped.figure(pose, of: wearer).drawings.first {
            preview = (wearer, image)
        }
    }
}

struct OutfitChoice: View {
    let store: FriendsStore
    @State private var updating = false
    @State private var failed = false

    var body: some View {
        if let shared = store.sharingOutfit {
            Toggle("Show my worn gear", isOn: Binding(get: { shared }, set: { value in
                let account = store.scope
                updating = true
                Task {
                    failed = !(await store.shareOutfit(value, account: account))
                    updating = false
                }
            }))
            .font(IronroadStyle.gameFont(size: 20))
            .foregroundStyle(IronroadStyle.cream)
            .disabled(updating)
            .accessibilityIdentifier("friends.gear.shared")
            RivalWords("When on, everybody who plays can see your outfit. Your bag stays private.", colour: IronroadStyle.muted)
            if failed { RivalWords("Could not change sharing. Try again.", colour: IronroadStyle.decayText) }
        }
    }
}

/// A returning player can leave the invitation here and come back later.
struct RivalEntry: View {
    let store: FriendsStore
    let open: () -> Void
    @State private var expanded = false

    var body: some View {
        VStack(spacing: 10) {
            if let profile = store.rival, let season = profile.season {
                RivalWords(profile.settings.state == .paused ? "Rivalry paused" : season.lead(name: profile.settings.name))
                RivalWords("Only you see your rival here.", colour: IronroadStyle.muted)
                if store.rivalProblem != nil { RivalWords("Showing your last season update.") }
            } else if let profile = store.rival {
                if expanded {
                    RivalSettingsPanel(store: store, started: open, closed: { expanded = false })
                } else {
                    Button(profile.settings.state == .unintroduced ? "MEET YOUR RIVAL" : "SET UP YOUR RIVAL") { expanded = true }
                        .buttonStyle(TrainQuietButtonStyle(height: 48, text: 19))
                        .accessibilityIdentifier("friends.rival.meet")
                }
            } else if store.rivalProblem != nil {
                RivalRetry(store: store)
            }
        }
        .padding(.top, 8)
    }
}

private struct RivalRetry: View {
    let store: FriendsStore
    var body: some View {
        Button("Refresh rival") { Task { await store.refreshRival() } }
            .buttonStyle(TrainQuietButtonStyle(height: 44, text: 18))
    }
}

private extension RivalSeason {
    func lead(name: String) -> String {
        let gap = playerXP - rivalXP
        if gap == 0 { return "Level at \(playerXP) XP" }
        return gap > 0 ? "You lead by \(gap) XP" : "\(name) leads by \(-gap) XP"
    }
}

private struct RivalDiary: View {
    let profile: RivalProfile
    let season: RivalSeason

    var body: some View {
        let name = profile.settings.name
        FriendsHeading("Season \(season.number)   Week \(season.week) of 12", size: 20)
        if profile.settings.state == .paused { RivalWords("Rivalry paused") }
        RivalWords(season.lead(name: name), colour: season.playerXP > season.rivalXP ? IronroadStyle.progress : IronroadStyle.figure)
        HStack {
            RivalWords("You\n\(season.playerXP) XP")
            Spacer()
            RivalWords("\(name)\n\(season.rivalXP) XP", colour: Color(hex: 0xE3C6F5))
        }
        .padding(12)
        .modifier(PhonePanelCell())
        if let result = season.previous {
            RivalWords("Season \(result.number)   You \(result.playerXP)   \(name) \(result.rivalXP)", colour: IronroadStyle.muted)
        }
        RivalWords("Usual training days per week   \(season.daysPerWeek)")
        RivalWords("Meetings this week   \(profile.meetingsThisWeek) of \(profile.effectiveLimit)")
        if let collection = profile.keepsakes {
            if let state = collection.plumKnot {
                PlumKnotStatus(state: state, rival: name)
            }
            RivalKeepsakeShelf(collection: collection)
        }
        if profile.settings.state == .active {
            VStack(spacing: 6) {
                FriendsHeading("Workout wagers", size: 20)
                RivalWords("\(name) earns one Kinetic for every 4,000 XP. You both need enough to cover the stakes.")
                RivalWords("Try a saved routine with three recent, similar sessions for each lift. Look for the offer before your first warm-up or working set.", colour: IronroadStyle.muted)
            }
            .padding(12)
            .modifier(PhonePanelCell())
        }
        FriendsHeading("Training diary", size: 20)
        if season.recent.isEmpty { RivalWords("The first entry arrives after a full day.") }
        ForEach(season.recent.reversed(), id: \.day) { day in
            VStack(spacing: 6) {
                HStack {
                    RivalWords("Day \(day.day)   \(day.kind)")
                    Spacer()
                    RivalWords("\(day.xp) XP", colour: IronroadStyle.figure)
                }
                if day.minutes > 0 {
                    RivalWords("\(day.minutes) min    Sleep \(day.sleepHours)h    Energy \(day.energy)", colour: IronroadStyle.muted)
                }
            }
            .padding(10)
            .modifier(PhonePanelCell())
        }
    }
}

struct RivalSettingsPanel: View {
    let store: FriendsStore
    var started: (() -> Void)?
    var closed: (() -> Void)?

    var body: some View {
        if let profile = store.rival {
            RivalForm(store: store, profile: profile, started: started, closed: closed)
                .id(profile.settings.revision)
        } else if store.rivalProblem != nil {
            RivalRetry(store: store)
        }
    }
}

private struct RivalForm: View {
    let store: FriendsStore
    let profile: RivalProfile
    let started: (() -> Void)?
    let closed: (() -> Void)?
    @State private var name: String?
    @State private var difficulty: RivalDifficulty?
    @State private var limit: Int?
    @State private var saving = false
    @State private var failed = false
    private var settings: RivalSettings { profile.settings }
    private var typed: String { name ?? settings.name }
    private var choice: RivalDifficulty { difficulty ?? settings.difficulty }
    private var times: Int { limit ?? settings.weeklyLimit }
    private var hasStarted: Bool { settings.state == .active || settings.state == .paused }
    private var valid: Bool { RivalSettings.keptName(typed) != nil }
    private var changed: Bool { typed != settings.name || choice != settings.difficulty || times != settings.weeklyLimit }

    var body: some View {
        VStack(spacing: 12) {
            FriendsHeading(hasStarted ? "Rival settings" : "Two travellers", size: 21)
            if !hasStarted {
                RivalWords("You sign the book at the first mile. A second traveller takes the pen. \"See you at the pass.\"")
                RivalWords("Your private computer rival trains independently, even on your days off. Earn more workout XP over 12 weeks to win.")
                RivalWords("Training starts from your recent weeks, or one day a week if you are new. It changes gradually between seasons.", colour: IronroadStyle.muted)
            }
            TextField("Rival name", text: Binding(get: { typed }, set: { name = $0 }))
                .font(IronroadStyle.gameFont(size: 23))
                .foregroundStyle(IronroadStyle.cream)
                .tint(IronroadStyle.figure)
                .autocorrectionDisabled()
                .padding(12)
                .modifier(PhonePanelCell())
                .accessibilityIdentifier("friends.rival.name")
            if !valid { RivalWords("Use 1 to 20 letters and leave out @.", colour: IronroadStyle.decayText) }
            HStack(spacing: 5) {
                option(.easy)
                option(.normal)
                option(.hardcore)
            }
            .disabled(profile.wager?.locked != nil)
            RivalWords(explanation)
            if let locked = profile.wager?.locked {
                if locked.workoutID == nil {
                    RivalWords("Difficulty stays fixed for this wager. Pausing also keeps both items locked.", colour: IronroadStyle.muted)
                } else {
                    RivalWords("Difficulty stays fixed for this workout wager.", colour: IronroadStyle.muted)
                }
            } else if hasStarted {
                RivalWords("Difficulty changes from the next planned week.", colour: IronroadStyle.muted)
            }
            Menu {
                Button("Match my training") { limit = 0 }
                ForEach(1...7, id: \.self) { n in Button("\(n) per week") { limit = n } }
            } label: {
                RivalWords(times == 0 ? "Meetings   Match my training" : "Meetings   Up to \(times) a week", colour: IronroadStyle.figure)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .modifier(PhonePanelCell())
            }
            .accessibilityIdentifier("friends.rival.frequency")
            RivalWords("This limits how often you meet. Your rival still trains on other days.", colour: IronroadStyle.muted)
            if failed { RivalWords("Could not save. Check the settings and try again.", colour: IronroadStyle.decayText) }
            if settings.state != .active || changed {
                Button(actionTitle) { save(.active) }
                    .buttonStyle(TrainStartButtonStyle(height: 48, text: 19))
                    .disabled(!valid)
                    .opacity(valid ? 1 : 0.5)
                    .accessibilityIdentifier("friends.rival.save")
            }
            if settings.state == .active {
                Button("Pause rivalry") { save(.paused) }
                    .buttonStyle(TrainQuietButtonStyle(height: 44, text: 18))
                    .disabled(changed)
                    .accessibilityIdentifier("friends.rival.pause")
            } else if let closed {
                Button("Not now") {
                    if settings.state == .unintroduced { save(.deferred) } else { closed() }
                }
                .buttonStyle(TrainQuietButtonStyle(height: 44, text: 18))
            }
        }
        .disabled(saving)
    }

    private func option(_ mode: RivalDifficulty) -> some View {
        Button(mode.rawValue.capitalized) { difficulty = mode }
            .buttonStyle(TrainQuietButtonStyle(height: 44, text: 18, colour: choice == mode ? IronroadStyle.figure : IronroadStyle.cream))
            .overlay { if choice == mode { RoundedRectangle(cornerRadius: 8).strokeBorder(IronroadStyle.figure) } }
    }

    private var explanation: String {
        switch choice {
        case .easy: "Your usual week gives you a good chance."
        case .normal: "A little more than your usual effort can put you ahead."
        case .hardcore: "Expect a strong challenge across the season."
        }
    }

    private var actionTitle: String {
        switch settings.state {
        case .active: "SAVE CHANGES"
        case .paused: "RESUME RIVALRY"
        case .deferred, .unintroduced: "START RIVALRY"
        }
    }

    private func save(_ state: RivalSettings.State) {
        let account = store.scope
        let requested = RivalSettings(revision: settings.revision, state: state,
                                      name: state == .deferred ? settings.name : typed,
                                      difficulty: choice, weeklyLimit: times)
        saving = true
        Task {
            let ok = await store.saveRival(requested, account: account)
            failed = !ok
            saving = false
            guard ok else { return }
            if state == .active { started?() } else { closed?() }
        }
    }
}

/// Friends submits season stakes. The workout store persists and retries workout stakes.
struct GearStakeForm: View {
    let profile: RivalProfile
    let workoutID: UUID?
    let submit: @MainActor (RivalWagerRequest) async -> Bool
    @State private var yours: String?
    @State private var theirs: String?
    @State private var review: RivalWagerRequest?
    @State private var sending = false
    @State private var problem = false

    private var rival: String { profile.settings.name }

    var body: some View {
        if let wager = profile.wager, let season = profile.season {
            VStack(spacing: 10) {
                if let locked = wager.locked {
                    receipt(locked)
                } else if profile.settings.state != .active {
                    RivalWords("Resume the rivalry to wager gear.")
                } else if workoutID == nil && season.week > 1 {
                    RivalWords("Season wagers open in the first week.")
                } else if wager.available.isEmpty || season.equipped.isEmpty {
                    RivalWords("Both of you need gear to make a wager.")
                } else {
                    choose(wager, season)
                }
                if let last = wager.last {
                    receipt(last)
                }
            }
            .disabled(sending)
            .alert("Lock both pieces?", isPresented: Binding(get: { review != nil }, set: { if !$0 { review = nil } }),
                   presenting: review) { request in
                Button("Lock both pieces", role: .destructive) {
                    sending = true
                    Task {
                        problem = !(await submit(request))
                        sending = false
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { request in
                Text("You risk \(item(request.yourItem)) for \(item(request.rivalItem)). \(terms) The winner keeps both. A draw returns both. This cannot be undone.")
            }
        }
    }

    private var terms: String {
        if workoutID != nil {
            return "Lock within five minutes. Your rival rolls fresh lifts when you lock. Most XP from comparable weighted working sets wins. Finish and sync within 24 hours or both items return."
        }
        return "Most workout XP in this 12-week season wins. Both pieces are held until the season ends. Pausing extends the hold."
    }

    @ViewBuilder private func choose(_ wager: RivalWager, _ season: RivalSeason) -> some View {
        FriendsHeading(workoutID == nil ? "Season wager" : "Workout wager", size: 20)
        RivalWords(terms)
        RivalWords("Optional. You can lose your piece. A draw returns both.", colour: IronroadStyle.muted)
        choice("\(rival) risks", selection: $theirs, from: season.equipped)
        choice("You risk", selection: $yours, from: wager.available)
        if problem { RivalWords("Wager unconfirmed. Refresh before trying again.", colour: IronroadStyle.decayText) }
        if let yours, let theirs, wager.available.contains(yours), season.equipped.contains(theirs) {
            if yours == theirs {
                RivalWords("Choose two different items.")
            } else {
                Button("REVIEW WAGER") {
                    review = RivalWagerRequest(revision: profile.settings.revision, season: season.number,
                                               yourItem: yours, rivalItem: theirs, workoutID: workoutID)
                }
                .buttonStyle(TrainStartButtonStyle(height: 46, text: 19))
                .accessibilityIdentifier("friends.wager.review")
            }
        }
    }

    private func choice(_ title: String, selection: Binding<String?>, from ids: [String]) -> some View {
        Menu {
            ForEach(ids, id: \.self) { id in Button(item(id)) { selection.wrappedValue = id } }
        } label: {
            HStack {
                RivalWords(title)
                Spacer()
                if let chosen = selection.wrappedValue, ids.contains(chosen) {
                    ItemArtwork(itemID: ItemID(rawValue: chosen), fit: .slot).frame(width: 36, height: 36)
                    RivalWords(item(chosen), colour: IronroadStyle.figure)
                } else {
                    RivalWords("Choose gear", colour: IronroadStyle.figure)
                }
                PhoneLinkChevron().foregroundStyle(IronroadStyle.muted)
            }
            .padding(10)
            .frame(minHeight: 48)
            .modifier(PhonePanelCell())
        }
    }

    private func receipt(_ stake: RivalStake) -> some View {
        VStack(spacing: 8) {
            let title = stake.workoutID == nil ? "Season \(stake.season)" : "Workout"
            FriendsHeading("\(title)   \(stake.status.capitalized)", size: 20)
            RivalWords("You   \(item(stake.yourItem))")
            RivalWords("\(rival)   \(item(stake.rivalItem))")
            if let mine = stake.playerXP, let other = stake.rivalXP {
                RivalWords("You \(mine) XP   \(rival) \(other) XP", colour: IronroadStyle.figure)
            }
            if stake.status == "locked" {
                RivalWords(stake.workoutID == nil ? "Both items are held until this season ends." : "Waiting for the workout result.")
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .modifier(PhonePanelCell())
    }

    private func item(_ id: String) -> String { ItemCatalog.name(of: ItemID(rawValue: id)) }
}

private struct RivalKeepsakeShelf: View {
    let collection: RookCollection
    @State private var selected: RookKeepsake?
    @State private var reading = false

    var body: some View {
        let available = collection.owned
        let choice = selected ?? available.last ?? .plumKnot
        VStack(spacing: 10) {
            FriendsHeading("Keepsakes found · \(available.count) of 3", size: 20)
            HStack(spacing: 8) {
                ForEach(RookKeepsake.allCases, id: \.self) { item in
                    let heldByRival = item == .plumKnot && collection.plumKnot == .rival
                    Button {
                        selected = item
                        reading = false
                    } label: {
                        ItemArtwork(itemID: item.itemID, fit: .slot)
                            .frame(width: 58, height: 58)
                            .opacity(available.contains(item) && !heldByRival ? 1 : 0.45)
                            .padding(6)
                            .frame(maxWidth: .infinity)
                            .background(TrainPalette.quiet, in: RoundedRectangle(cornerRadius: 8))
                            .overlay {
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(choice == item ? IronroadStyle.figure : TrainPalette.quietEdge)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("friends.keepsake.\(item.rawValue)")
                }
            }
            FriendsHeading(ItemCatalog.name(of: choice.itemID), size: 19)
            if !available.contains(choice) {
                RivalWords(choice.unlock, colour: IronroadStyle.figure)
            }
            RivalWords(choice.benefit)
            if let scores = collection.scores {
                Button(reading ? "Close scorebook" : "Open scorebook") {
                    selected = .missingPage
                    reading.toggle()
                }
                .buttonStyle(TrainQuietButtonStyle(height: 44, text: 18, colour: IronroadStyle.figure))
                .accessibilityIdentifier("friends.rival.scorebook")
                if reading { scorebook(scores) }
            }
        }
        .padding(12)
        .modifier(PhonePanelCell())
    }

    @ViewBuilder private func scorebook(_ scores: [RookScorebookEntry]) -> some View {
        if let record = collection.record {
            RivalWords(record, colour: IronroadStyle.figure)
            if let best = collection.bestXP { RivalWords("Best match · \(best) XP") }
            if let close = collection.closestDefeat(timed: false) {
                RivalWords("Closest defeat · \(close.line)")
            }
            if let close = collection.closestDefeat(timed: true) {
                RivalWords("Closest race lost · \(close.line)")
            }
            FriendsHeading("Your matches", size: 20)
            RivalWords("Your score comes first. Targets show what it takes to beat that performance.", colour: IronroadStyle.muted)
            LazyVStack(spacing: 10) {
                ForEach(scores.indices, id: \.self) { index in
                    let score = scores[index]
                    VStack(spacing: 4) {
                        let day = score.playedAt.formatted(date: .abbreviated, time: .omitted)
                        RivalWords("\(day) · \(score.result)", colour: score.outcome == .won ? IronroadStyle.progress : IronroadStyle.figure)
                        RivalWords(score.line)
                        if let target = score.targetLine { RivalWords("Target · \(target)", colour: IronroadStyle.muted) }
                    }
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity)
                    .background(TrainPalette.quiet, in: RoundedRectangle(cornerRadius: 8))
                }
            }
        } else {
            RivalWords("Your next verified match will be written here.")
        }
    }
}
