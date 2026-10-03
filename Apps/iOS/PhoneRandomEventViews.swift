import IronroadCore
import SwiftUI
import UIKit

/// The components accept display facts; none can create evidence or grant an item.
struct RandomEventNotice {
    var title: String = RandomEventPresentationCopy.visitor
    var challenge: String
    var lampGrade: RandomEventLampGrade
    var bestMetres: Int
    var targetMetres: Int
    var checking: Bool
    var verified: Bool
    var cosmeticAwarded: Bool
    var cosmeticAlreadyOwned: Bool
    var departsAt: Date?

    var lampName: String {
        switch lampGrade {
        case .lesser: "Lesser lamp"
        case .standard: "Standard lamp"
        case .greater: "Greater lamp"
        case .radiant: "Radiant lamp"
        }
    }
    var progress: RandomEventBoardProgress {
        .init(bestMetres: bestMetres, targetMetres: targetMetres)
    }
    func remaining(at now: Date) -> String {
        guard let departsAt else { return "No visit time limit" }
        let days = max(0, Int(ceil(departsAt.timeIntervalSince(now) / 86_400)))
        return days < 1 ? "Less than a day remaining" : "\(days) \(days == 1 ? "day" : "days") remaining"
    }
}

struct RandomEventArtwork {
    var road = "RoadwardenRoad"
    var foreground = "RoadwardenRoadForeground"
    var character = "RoadwardenCharacter"
    var farewell = "RoadwardenFarewell"
    func lamp(for grade: RandomEventLampGrade) -> String {
        switch grade {
        case .lesser: "RoadwardenLampLesser"
        case .standard: "RoadwardenLampStandard"
        case .greater: "RoadwardenLampGreater"
        case .radiant: "RoadwardenLampRadiant"
        }
    }
    var cosmetic = "RoadwardenBoots"
    var parchment = "RoadwardenParchment"
}

/// Shared by the live interruption and the isolated visual walkthrough.
struct PhoneRandomEventArrivalBanner: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(RandomEventPresentationCopy.arrival).font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text(RandomEventPresentationCopy.visitor).font(.subheadline)
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(IronroadStyle.darkLabel).background(IronroadStyle.cream)
            .overlay(Rectangle().stroke(IronroadStyle.phoneBronze, lineWidth: 2))
            .padding(16).accessibilityIdentifier("event.arrival-banner")
    }
}

struct PhoneRandomEventBoard: View {
    var notice: RandomEventNotice?
    var stage: RandomEventPresentationStage = .board
    var artwork = RandomEventArtwork()
    var continueAction: () -> Void
    var reduceMotionOverride: Bool? = nil
    var referenceDate: Date? = nil
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }
    @Environment(\.scenePhase) private var scenePhase
    @State private var stampLanded = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if let notice {
                    RandomEventRoadScene(artwork: artwork, portrait: true, reduceMotionOverride: reduceMotionOverride)
                        .frame(height: stage == .stamp ? 120 : 230)
                    noticePaper(notice)
                } else {
                    EventParchment(artwork: artwork) {
                        Text(RandomEventPresentationCopy.quiet).font(.system(.title2, design: .serif).bold())
                        Text(RandomEventPresentationCopy.quietDetail).font(.body)
                    }
                    .padding(16)
                    Image(artwork.road).resizable().scaledToFill()
                        .frame(height: 230).clipped().accessibilityHidden(true)
                    Text("There is nothing to hurry.")
                        .font(.body.italic()).foregroundStyle(IronroadStyle.cream)
                        .padding(20)
                }
            }
            .background(Color(red: 0.25, green: 0.20, blue: 0.13))
            .overlay(Rectangle().stroke(IronroadStyle.phoneBronze, lineWidth: 3))
            .padding(16)
        }
        .background(IronroadStyle.background)
        .safeAreaInset(edge: .bottom) {
            if notice?.verified == true {
                EventAction(title: "Continue", identifier: "event.continue", action: continueAction)
                    .padding(.horizontal, 16).padding(.bottom, 8)
                    .background(IronroadStyle.background)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(notice == nil ? "event.quiet" : "event.board")
        .task(id: stage) {
            guard stage == .stamp else { stampLanded = false; return }
            guard !reduceMotion, scenePhase == .active else { stampLanded = true; return }
            withAnimation(.spring(duration: 0.4, bounce: 0.12)) { stampLanded = true }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { stampLanded = true }
        }
    }

    private func noticePaper(_ notice: RandomEventNotice) -> some View {
        EventParchment(artwork: artwork) {
            if stage == .stamp, notice.verified {
                // Keep the stamp above the fold and in its own space. It must
                // be visible before Continue on a short phone.
                HStack {
                    Spacer(minLength: 0)
                    Text("COMPLETE").font(.system(size: 30, weight: .black, design: .serif))
                        .accessibilityIdentifier("event.complete-stamp")
                        .accessibilityLabel("Complete")
                        .tracking(2).foregroundStyle(Color(red: 0.12, green: 0.28, blue: 0.18))
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .overlay(RoundedRectangle(cornerRadius: 3)
                            .stroke(Color(red: 0.12, green: 0.28, blue: 0.18), lineWidth: 3))
                        .rotationEffect(.degrees(-5))
                        .scaleEffect(stampLanded || reduceMotion ? 1 : 1.12)
                        .opacity(stampLanded || reduceMotion ? 1 : 0)
                    Spacer(minLength: 0)
                }.padding(.vertical, 16).allowsHitTesting(false)
            }
            Text(notice.title).font(.system(.title2, design: .serif).bold())
                .accessibilityAddTraits(.isHeader)
            Text("Endurance").font(.subheadline)
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: notice.verified ? "checkmark.square" : "square")
                    .font(.title3).accessibilityHidden(true)
                Text(notice.challenge).font(.system(.title3, design: .serif).bold())
                    .fixedSize(horizontal: false, vertical: true)
            }.padding(.vertical, 8)
            VStack(alignment: .leading, spacing: 8) {
                if !notice.verified || notice.bestMetres > 0 {
                    Text("Best outing").font(.subheadline)
                    Text("\(notice.progress.bestKilometres) / \(notice.progress.targetKilometres) km")
                        .font(.headline.monospacedDigit())
                        .contentTransition(.numericText())
                }
                ProgressView(value: notice.verified ? 1 : notice.progress.fraction)
                    .tint(Color(red: 0.20, green: 0.34, blue: 0.24))
                    .accessibilityLabel("Best outing")
                    .accessibilityValue(notice.verified ? RandomEventPresentationCopy.verified :
                        "\(notice.progress.bestKilometres) km")
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.5), value: notice.bestMetres)
            Text(notice.verified ? RandomEventPresentationCopy.verified :
                 notice.checking ? RandomEventPresentationCopy.checking : notice.remaining(at: referenceDate ?? Date()))
                .font(.subheadline.weight(notice.verified ? .bold : .regular))
                .accessibilityIdentifier("event.proof-status")
                .accessibilityLabel(notice.verified ? RandomEventPresentationCopy.verified :
                    notice.checking ? RandomEventPresentationCopy.checking : "Challenge in progress")
            Divider().overlay(IronroadStyle.phoneBronze)
            rewardRow(image: artwork.lamp(for: notice.lampGrade) + "Icon", title: notice.lampName, subtitle: "Guaranteed reward")
            rewardRow(image: artwork.cosmetic + "Icon", title: "Roadwarden's Boots",
                      subtitle: notice.cosmeticAlreadyOwned ? "Keepsake collected" : "Possible keepsake")

        }
    }

    private func rewardRow(image: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            Image(image).resizable().scaledToFit().frame(width: 48, height: 48).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(subtitle).font(.subheadline)
            }
        }
    }
}

struct PhoneRandomEventEncounter: View {
    var notice: RandomEventNotice
    var stage: RandomEventPresentationStage
    var artwork = RandomEventArtwork()
    var advance: () -> Void
    var skip: () -> Void
    var reduceMotionOverride: Bool? = nil
    var referenceDate: Date? = nil
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.celebrationFeedback) private var feedback
    @State private var moved = false
    @State private var animatedStage: RandomEventPresentationStage?
    @AccessibilityFocusState private var headingFocused: Bool

    private var isScene: Bool { [.arrival, .challenge, .farewell].contains(stage) }
    private var title: String {
        switch stage {
        case .lamp: notice.lampName
        case .cosmetic: "Roadwarden's Boots"
        case .casket, .opening: "A promise kept"
        default: notice.title
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("IRONROAD").font(.system(.headline, design: .serif))
                Spacer()
                Button("Skip", action: skip).frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("event.skip")
            }.foregroundStyle(IronroadStyle.cream).padding(.horizontal, 20)
            if stage == .stamp || stage == .board || (!notice.verified && !isScene)
                || (stage == .cosmetic && !notice.cosmeticAwarded) {
                PhoneRandomEventBoard(notice: notice, stage: stage, artwork: artwork,
                    continueAction: advance, reduceMotionOverride: reduceMotionOverride, referenceDate: referenceDate)
            } else {
                ScrollView {
                    VStack(spacing: 18) {
                        if isScene {
                            RandomEventRoadScene(artwork: artwork, portrait: false,
                                                farewell: stage == .farewell, arrived: moved,
                                                reduceMotionOverride: reduceMotionOverride)
                                .containerRelativeFrame(.vertical) { height, _ in
                                    min(350, max(180, height * 0.57))
                                }
                            EventParchment(artwork: artwork) {
                                heading
                                Text(sceneCopy).font(.body).fixedSize(horizontal: false, vertical: true)
                                if stage == .challenge {
                                    Text("Endurance").font(.subheadline)
                                    Text(notice.lampName).font(.headline)
                                    Text(notice.cosmeticAlreadyOwned ? "Keepsake collected" : "Roadwarden's Boots — possible")
                                        .font(.subheadline)
                                    Text(notice.remaining(at: referenceDate ?? Date())).font(.subheadline)
                                }
                                if stage == .farewell { Text("Until our paths cross again.").font(.subheadline) }
                            }
                        } else {
                            Text(notice.title).font(.system(.subheadline, design: .serif))
                                .foregroundStyle(IronroadStyle.muted)
                            if stage == .cosmetic {
                                Text("A rare keepsake").font(.body.italic()).foregroundStyle(IronroadStyle.levelUp)
                            }
                            heading.foregroundStyle(IronroadStyle.cream)
                            rewardStage.frame(height: 300)
                            if stage == .lamp || stage == .cosmetic {
                                if stage == .cosmetic { Text("Cosmetic").font(.subheadline) }
                                Text(RandomEventPresentationCopy.bag).font(.body)
                                    .accessibilityIdentifier("event.reward-in-bag")
                            } else {
                                Text("Your reward awaits.").font(.body.italic())
                            }
                        }
                    }.padding(.horizontal, 20).padding(.bottom, 20)
                }
                EventAction(title: stage == .casket ? "Open casket" : stage == .farewell ? "Return" : "Continue",
                            identifier: stage == .casket ? "event.open-casket" : "event.continue", action: advance)
                    .padding(.horizontal, 20).padding(.bottom, 12)
            }
        }
        .background(IronroadStyle.background).foregroundStyle(IronroadStyle.cream)
        .accessibilityElement(children: .contain).accessibilityIdentifier("event.\(stage.rawValue)")
        .task(id: "\(stage.rawValue):\(scenePhase)") {
            guard scenePhase == .active, animatedStage != stage else { return }
            animatedStage = stage
            celebrateRewardStage()
            if reduceMotion {
                moved = true
            } else {
                moved = false
                withAnimation(.easeOut(duration: stage == .opening ? 0.7 : 0.65)) { moved = true }
            }
            headingFocused = true
            // Readable stages remain until the player continues. Automatic motion
            // never runs an off-screen state transition after backgrounding.
        }
        .onChange(of: scenePhase) { _, phase in
            // Finish decorative motion in place. No timers or state advances
            // survive backgrounding and returning never replays the entrance.
            if phase != .active { moved = true }
        }
    }

    /// Once per stage per encounter (`animatedStage` guards the caller), and
    /// only for a verified notice: an unverified one shows the board, not
    /// the reward.
    private func celebrateRewardStage() {
        guard notice.verified else { return }
        switch stage {
        case .opening:
            feedback.celebrate(.medium)
        case .lamp:
            if let grade = LampGrade(itemID: notice.lampGrade.itemID) {
                feedback.celebrate(CelebrationSize.forLamp(grade))
            }
        default:
            break
        }
    }

    private var heading: some View {
        Text(title).font(.system(.title2, design: .serif).bold())
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader).accessibilityFocused($headingFocused)
    }
    private var sceneCopy: String {
        switch stage {
        case .challenge: notice.challenge
        case .farewell: "The road is yours."
        default: RandomEventPresentationCopy.greeting
        }
    }
    @ViewBuilder private var rewardStage: some View {
        if stage == .lamp || stage == .cosmetic {
            ZStack {
                Ellipse().fill(RadialGradient(
                    colors: [IronroadStyle.levelUp.opacity(0.28), .clear],
                    center: .center, startRadius: 4, endRadius: 145))
                    .frame(width: 280, height: 220).accessibilityHidden(true)
                Image(stage == .lamp ? artwork.lamp(for: notice.lampGrade) : artwork.cosmetic)
                    .resizable().scaledToFit().padding(12)
                    .offset(y: moved || reduceMotion ? 0 : 20)
                    .opacity(moved || reduceMotion ? 1 : 0)
                    .accessibilityLabel(stage == .lamp ? notice.lampName : "Roadwarden's Boots")
            }
        } else {
            RoadwardenCasketRig(isOpen: stage == .opening && (moved || reduceMotion),
                                reduceMotion: reduceMotion)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(stage == .opening ? "Open casket" : "Reward casket")
        }
    }
}

struct RandomEventRoadScene: View {
    var artwork: RandomEventArtwork
    var portrait: Bool
    var farewell = false
    var arrived = true
    var reduceMotionOverride: Bool? = nil
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }
    private var entering: Bool { !portrait && !reduceMotion && !arrived }
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .top) {
                // Four render planes share one composition: distant plate,
                // near road, traveller, then motes. Entrance-only offsets keep
                // the horizon steady once the visitor has arrived.
                Image(artwork.road).resizable().scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .scaleEffect(1.02).offset(x: entering ? -2 : 0)
                Image(artwork.foreground).resizable().scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .scaleEffect(1.04).offset(x: entering ? 3 : 0, y: entering ? 1 : 0)
                LinearGradient(colors: [.black.opacity(0.08), .clear, .black.opacity(0.20)],
                               startPoint: .top, endPoint: .bottom)
                RoadwardenCharacterRig(farewell: farewell, animated: arrived && !portrait,
                                        reduceMotion: reduceMotion)
                    .aspectRatio(2.0 / 3.0, contentMode: .fit)
                    .frame(height: portrait ? geometry.size.height * 1.85 : geometry.size.height * 0.98)
                    .offset(x: arrived || reduceMotion ? 0 : 12, y: portrait ? 0 : 4)
                    .opacity(arrived || reduceMotion ? 1 : 0)
                // Board portraits stay still; inactive scenes are paused by
                // the particle component and Reduce Motion omits it entirely.
                RoadwardenMotes(reduceMotion: reduceMotion || portrait)
            }.frame(width: geometry.size.width, height: geometry.size.height, alignment: .top).clipped()
        }.accessibilityHidden(true)
    }
}

private struct EventParchment<Content: View>: View {
    let artwork: RandomEventArtwork
    let content: Content
    init(artwork: RandomEventArtwork, @ViewBuilder content: () -> Content) {
        self.artwork = artwork
        self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content }
            .frame(maxWidth: .infinity, alignment: .leading).padding(24)
            .foregroundStyle(IronroadStyle.darkLabel)
            .background {
                ZStack {
                    IronroadStyle.cream
                    Image(artwork.parchment).resizable().scaledToFill().opacity(0.62)
                    // The centre stays light enough for every dynamic text size.
                    Color(red: 0.94, green: 0.87, blue: 0.70).opacity(0.38)
                }.clipped().accessibilityHidden(true)
            }
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3)
                .stroke(IronroadStyle.phoneBronze.opacity(0.8), lineWidth: 2))
            .shadow(color: .black.opacity(0.28), radius: 5, y: 3)
            .overlay(alignment: .topLeading) { pin.padding(8) }
            .overlay(alignment: .topTrailing) { pin.padding(8) }
    }
    private var pin: some View {
        Circle().fill(IronroadStyle.phoneBronze).frame(width: 5, height: 5).accessibilityHidden(true)
    }
}

/// The reveal's full-width bronze action; shared with the diary reward
/// chest screen, which reuses this reveal's layout.
struct EventAction: View {
    var title: String
    var identifier: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                .padding(.vertical, 4).foregroundStyle(IronroadStyle.cream)
                .background(Color(red: 0.32, green: 0.25, blue: 0.14))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(IronroadStyle.phoneBronze, lineWidth: 2))
        }.buttonStyle(.plain).accessibilityIdentifier(identifier)
    }
}

extension UIApplication {
    /// Permission sheets and unrelated UIKit presentations defer automatic arrival.
    @MainActor var eventHasSystemPresentation: Bool {
        connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            .filter(\.isKeyWindow).contains { $0.rootViewController?.presentedViewController != nil }
    }
}
