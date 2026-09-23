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
    var character = "RoadwardenCharacter"
    var farewell = "RoadwardenFarewell"
    var lamp = "RoadwardenLamp"
    var cosmetic = "RoadwardenBoots"
    var casketBase = "RoadwardenCasketBase"
    var casketLid = "RoadwardenCasketLid"
}

struct PhoneRandomEventBoard: View {
    var notice: RandomEventNotice?
    var stage: RandomEventPresentationStage = .board
    var artwork = RandomEventArtwork()
    var continueAction: () -> Void
    var reduceMotionOverride: Bool? = nil
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }
    @State private var stampLanded = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if let notice {
                    RandomEventRoadScene(artwork: artwork, portrait: true, reduceMotionOverride: reduceMotionOverride)
                        .frame(height: 205)
                    noticePaper(notice)
                } else {
                    EventParchment {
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
            stampLanded = false
            guard stage == .stamp else { return }
            withAnimation(reduceMotion ? .easeIn(duration: 0.18) : .spring(duration: 0.4, bounce: 0.18)) {
                stampLanded = true
            }
        }
    }

    private func noticePaper(_ notice: RandomEventNotice) -> some View {
        EventParchment {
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
                 notice.checking ? RandomEventPresentationCopy.checking : notice.remaining(at: Date()))
                .font(.subheadline.weight(notice.verified ? .bold : .regular))
                .accessibilityIdentifier("event.proof-status")
                .accessibilityLabel(notice.verified ? RandomEventPresentationCopy.verified :
                    notice.checking ? RandomEventPresentationCopy.checking : "Challenge in progress")
            Divider().overlay(IronroadStyle.phoneBronze)
            rewardRow(image: artwork.lamp, title: notice.lampName, subtitle: "Guaranteed reward")
            rewardRow(image: artwork.cosmetic, title: "Roadwarden's Boots",
                      subtitle: notice.cosmeticAlreadyOwned ? "Keepsake collected" : "Possible keepsake")
        }
        .overlay {
            if stage == .stamp, notice.verified {
                Text("COMPLETE").font(.system(.largeTitle, design: .serif).bold())
                    .tracking(2).foregroundStyle(Color(red: 0.10, green: 0.25, blue: 0.16))
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .overlay(Rectangle().stroke(Color(red: 0.10, green: 0.25, blue: 0.16), lineWidth: 3))
                    .rotationEffect(.degrees(-9))
                    .scaleEffect(stampLanded || reduceMotion ? 1 : 1.8)
                    .opacity(stampLanded ? 1 : 0)
                    .accessibilityHidden(true).allowsHitTesting(false)
            }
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
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }
    @Environment(\.scenePhase) private var scenePhase
    @State private var moved = false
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
            if stage == .stamp || stage == .board || (!notice.verified && !isScene) {
                PhoneRandomEventBoard(notice: notice, stage: stage, artwork: artwork,
                    continueAction: advance, reduceMotionOverride: reduceMotionOverride)
            } else {
                ScrollView {
                    VStack(spacing: 18) {
                        if isScene {
                            RandomEventRoadScene(artwork: artwork, portrait: false,
                                                farewell: stage == .farewell, arrived: moved,
                                                reduceMotionOverride: reduceMotionOverride)
                                .frame(height: 350)
                            EventParchment {
                                heading
                                Text(sceneCopy).font(.body).fixedSize(horizontal: false, vertical: true)
                                if stage == .challenge {
                                    Text("Endurance").font(.subheadline)
                                    Text(notice.lampName).font(.headline)
                                    Text(notice.cosmeticAlreadyOwned ? "Keepsake collected" : "Roadwarden's Boots — possible")
                                        .font(.subheadline)
                                    Text(notice.remaining(at: Date())).font(.subheadline)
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
            guard scenePhase == .active else { return }
            moved = false
            withAnimation(reduceMotion ? .easeInOut(duration: 0.18) : .easeOut(duration: stage == .opening ? 0.7 : 0.65)) {
                moved = true
            }
            headingFocused = true
            // Readable stages remain until the player continues. Automatic motion
            // never runs an off-screen state transition after backgrounding.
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
            Image(stage == .lamp ? artwork.lamp : artwork.cosmetic).resizable().scaledToFit()
                .offset(y: moved || reduceMotion ? 0 : 28)
                .opacity(moved ? 1 : 0)
                .accessibilityLabel(stage == .lamp ? notice.lampName : "Roadwarden's Boots")
        } else {
            ZStack {
                if stage == .opening {
                    Ellipse().fill(RadialGradient(colors: [IronroadStyle.levelUp.opacity(0.5), .clear],
                        center: .center, startRadius: 5, endRadius: 120))
                        .frame(width: 230, height: 170).opacity(moved ? 1 : 0)
                }
                Image(artwork.casketBase).resizable().scaledToFit()
                Image(artwork.casketLid).resizable().scaledToFit()
                    .rotation3DEffect(.degrees(stage == .opening && moved && !reduceMotion ? -72 : 0),
                                      axis: (x: 1, y: 0.3, z: 0), anchor: .init(x: 0.64, y: 0.47), perspective: 0.3)
                    .offset(y: -39)
                    .opacity(stage == .opening && reduceMotion ? 0 : 1)
            }.accessibilityLabel(stage == .opening ? "Open casket" : "Reward casket")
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
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .top) {
                Image(farewell ? artwork.farewell : artwork.road).resizable().scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height).clipped()
                if !farewell {
                    Image(artwork.character).resizable().scaledToFit()
                        .frame(height: portrait ? geometry.size.height * 2.1 : geometry.size.height * 0.98)
                        .offset(x: arrived || reduceMotion ? 0 : 22, y: portrait ? -8 : 6)
                        .opacity(arrived ? 1 : 0)
                }
            }.frame(width: geometry.size.width, height: geometry.size.height).clipped()
        }.accessibilityHidden(true)
    }
}

private struct EventParchment<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content }
            .frame(maxWidth: .infinity, alignment: .leading).padding(20)
            .foregroundStyle(IronroadStyle.darkLabel)
            .background(IronroadStyle.cream)
            .overlay(Rectangle().stroke(IronroadStyle.phoneBronze.opacity(0.7), lineWidth: 2))
            .overlay(alignment: .topLeading) { pin.padding(8) }
            .overlay(alignment: .topTrailing) { pin.padding(8) }
    }
    private var pin: some View {
        Circle().fill(IronroadStyle.phoneBronze).frame(width: 5, height: 5).accessibilityHidden(true)
    }
}

private struct EventAction: View {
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
