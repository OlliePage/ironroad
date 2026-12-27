import IronroadCore
import SwiftUI

/// The measurements of the card that ticks off a visit's diary tasks. An
/// iPhone's card is the width of the phone and hangs from its top; an iPad's
/// stands in the middle of the window at one width, with room for its rows.
struct DiaryTaskCardLook {
    var width: CGFloat?
    var padding = EdgeInsets(top: 12, leading: 12, bottom: 14, trailing: 12)
    var verticalMargin: CGFloat = 0
    var spacing: CGFloat = 10
    var pip: CGFloat = 9
    var pipGap: CGFloat = 6
    var crestGap: CGFloat = 12
    var barGap: CGFloat = 7
    var barWidth: CGFloat = 320
    var rowSpacing: CGFloat = 6
    var rowPadding = CGSize(width: 9, height: 8)
    var rowGap: CGFloat = 9
    var rowTextGap: CGFloat = 3
    var progressGap: CGFloat = 4
    var taskText: CGFloat = 17
    var rowLabel: CGFloat = 14
    var box: CGFloat = 24
    var keepsProgressRoom = false
    var chatPadding = CGSize(width: 13, height: 11)
    var actionsTop: CGFloat = 2
    var buttonGap: CGFloat = 8

    static let phone = DiaryTaskCardLook()
    static let pad = DiaryTaskCardLook(
        width: DiaryCelebrationLayout.taskCardWidth,
        padding: EdgeInsets(top: 25, leading: 22, bottom: 22, trailing: 22), verticalMargin: 40, spacing: 15,
        pip: 10, pipGap: 7, crestGap: 16, barGap: 9, barWidth: .infinity,
        rowSpacing: 8, rowPadding: CGSize(width: 13, height: 15), rowGap: 16, rowTextGap: 6, progressGap: 9,
        taskText: PadPanes.Size.body, rowLabel: PadPanes.Size.caption, box: 26, keepsProgressRoom: true,
        chatPadding: CGSize(width: 19, height: 17), actionsTop: 6, buttonGap: 12)
}

/// The celebration on an iPad: the iPhone's own pieces, words and beats, laid
/// out across the window. Lying on its side it has the crest on one side and
/// the words on the other; upright, one column in the middle.
extension PhoneDiaryCelebrationView {
    // MARK: - A finished tier

    func padTierHero(_ page: DiaryCelebrationTierPage, elapsed: Double, window: DiaryCelebrationLayout) -> some View {
        let times = HeroTimes(page)
        let gold = page.tier == .elite || page.isDiaryComplete
        let crestSize = window.crestSize
        let halves = window.standsInHalves
        // One arrangement or the other round the same two groups, so turning
        // the iPad moves the crest across rather than drawing another.
        let arrangement = halves
            ? AnyLayout(HStackLayout(alignment: page.rewardItems.isEmpty ? .center : .top, spacing: window.halfGap))
            : AnyLayout(VStackLayout(spacing: 20))
        return ZStack(alignment: .topLeading) {
            dim(page.isDiaryComplete ? 0.95 : 0.93, elapsed: elapsed)
            ScrollView(.vertical, showsIndicators: false) {
                arrangement {
                    VStack(spacing: 20) {
                        heroKicker(page, elapsed: elapsed, at: times.kicker)
                        crest(glyph: PixelSprite.glyph(forDiaryIcon: page.icon), gold: gold, scale: window.crestScale,
                              elapsed: elapsed, at: times.crest, drop: true, dropDuration: times.crestDuration)
                            .frame(width: crestSize, height: crestSize)
                            .background { heroShow(page, elapsed: elapsed, times: times, window: window) }
                            .reportFrame(CelebrationAnchors.coin)
                            .zIndex(-1)
                        heroBar(page, elapsed: elapsed, times: times, width: DiaryCelebrationLayout.barWidth)
                        heroHeadline(page, elapsed: elapsed, at: times.headline)
                    }
                    .frame(width: window.column)
                    VStack(spacing: 18) {
                        heroChat(page, elapsed: elapsed, times: times, padding: DiaryTaskCardLook.pad.chatPadding)
                        if let lastTask = page.lastTaskText {
                            let r = reveal(elapsed, at: times.detail)
                            Text(lastTask)
                                .font(IronroadStyle.font(.body, size: 17))
                                .foregroundStyle(CelebrationPalette.muted)
                                .lineSpacing(1.6)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: 360)
                                .opacity(r.opacity).offset(y: r.offset)
                        }
                        if !page.rewardItems.isEmpty {
                            rewardChest(page, elapsed: elapsed, at: times.reward, size: window.chestSize)
                                .padding(.top, 10)
                        }
                        heroActions(page, elapsed: elapsed, times: times)
                            .frame(width: DiaryCelebrationLayout.buttonWidth)
                            .padding(.top, 8)
                    }
                    .frame(width: window.column)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 40)
                .frame(width: window.size.width)
                .frame(minHeight: window.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(width: window.size.width, height: window.size.height, alignment: .topLeading)
        .contentShape(Rectangle())
        .onTapGesture { skipToSettled(.tier(page)) }
    }

    /// The light and the sparks, hung on the crest itself: when a turn slides
    /// the crest to its new place they go with it, and none is left behind.
    /// The light keeps the iPhone's proportions to the crest.
    private func heroShow(_ page: DiaryCelebrationTierPage, elapsed: Double, times: HeroTimes,
                          window: DiaryCelebrationLayout) -> some View {
        let crest = window.crestSize
        let script = heroScript(page)
        let burst = fireworks.centre
        return ZStack {
            coinBackdrop(centre: CGPoint(x: crest / 2, y: crest / 2), glow: crest * 236 / 144, rays: crest * 364 / 144,
                         elapsed: elapsed, glowAt: times.glow, bounceGlow: !times.big)
                .frame(width: crest, height: crest)
            if !skipped, let script {
                DiaryFireworksLayer(script: script, elapsedMS: elapsed, front: false)
                    .frame(width: window.size.width, height: window.size.height)
                    .offset(x: window.size.width / 2 - burst.x, y: window.size.height / 2 - burst.y)
            }
        }
        .frame(width: crest, height: crest)
    }

    // MARK: - Several diaries at once

    func padCatchUp(_ page: DiaryCelebrationCatchUpPage, elapsed: Double, window: DiaryCelebrationLayout) -> some View {
        let r = reveal(elapsed, at: 120)
        let actions = shown(elapsed, at: 800)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: window.listColumns)
        return ZStack(alignment: .topLeading) {
            dim(0.93, elapsed: elapsed)
            if let script = catchUpScript(page) {
                DiaryFireworksLayer(script: script, elapsedMS: elapsed, front: false)
                    .frame(width: window.size.width, height: window.size.height)
            }
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    Text(DiaryCopy.severalDiariesAdvanced)
                        .font(IronroadStyle.font(.title, size: 38)).tracking(1)
                        .foregroundStyle(CelebrationPalette.gold)
                        .shadow(color: CelebrationPalette.headlineShadow, radius: 0, x: 3, y: 3)
                        .multilineTextAlignment(.center)
                        .reportFrame(CelebrationAnchors.coin)
                        .padding(.bottom, 26)
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(page.items) { item in
                            HStack {
                                Text("\(item.diaryName) · \(DiaryCopy.tierName(item.tier))")
                                    .font(IronroadStyle.font(.body, size: 20)).foregroundStyle(CelebrationPalette.cream)
                                Spacer()
                                if item.alreadyClaimed || claimState == .claimed {
                                    Text(DiaryCopy.claimed).font(IronroadStyle.font(.body, size: 16))
                                        .foregroundStyle(CelebrationPalette.greenHi)
                                }
                            }
                            .padding(.horizontal, 18)
                            .frame(height: 58)
                            .background(StoneBevel(fill: CelebrationPalette.stone, dark: IronroadStyle.skillEdge))
                        }
                    }
                    // The answer to Claim all has its line kept, so nothing
                    // under the player's finger moves when it comes.
                    ZStack { claimMessage(landed: true) }
                        .frame(height: 34)
                    VStack(spacing: 8) {
                        Button(DiaryCopy.claimAll) { queue.claimAll(page) }
                            .buttonStyle(CelebrationButtonStyle(kind: .primary, big: true))
                            .padHover(cornerRadius: 4)
                            .disabled(claimState == .claiming || claimState == .claimed)
                            .accessibilityIdentifier("phone.diary.celebration.claim-all")
                        Button(DiaryCopy.continueAction, action: queue.advance)
                            .buttonStyle(CelebrationButtonStyle(kind: .quiet))
                            .padHover(cornerRadius: 4)
                            .accessibilityIdentifier("phone.diary.celebration.continue")
                    }
                    .frame(width: DiaryCelebrationLayout.buttonWidth)
                    .opacity(actions ? 1 : 0)
                    .allowsHitTesting(actions)
                }
                .frame(width: window.listWidth)
                .opacity(r.opacity)
                .padding(.vertical, 40)
                .frame(width: window.size.width)
                .frame(minHeight: window.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(width: window.size.width, height: window.size.height, alignment: .topLeading)
    }

    // MARK: - Keyboard

    /// Return and Space press the page's main button, or end its opening first
    /// as a tap does. Escape is the cross. A reward chest answers Return itself.
    func keys(_ page: DiaryCelebrationPage) -> some View {
        ZStack {
            if queue.show.chest == nil { PadDiaryMainKeys { press(page) } }
            PadDiaryKey(key: .escape, action: queue.closeAll)
        }
    }

    private func press(_ page: DiaryCelebrationPage) {
        if skipToSettled(page) { return }
        switch page {
        case .tier(let tier) where Self.opensChest(tier): queue.showChest()
        case .catchUp(let several) where claimState != .claimed: queue.claimAll(several)
        default: queue.advance()
        }
    }
}

/// Return and Space, for the one thing a page is asking.
struct PadDiaryMainKeys: View {
    let action: () -> Void

    var body: some View {
        PadDiaryKey(key: .return, action: action)
        PadDiaryKey(key: .space, action: action)
    }
}

/// A key with nothing to see or touch.
private struct PadDiaryKey: View {
    let key: KeyEquivalent
    let action: () -> Void

    var body: some View {
        Button(action: action) { Color.clear.frame(width: 1, height: 1).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .keyboardShortcut(key, modifiers: [])
            .opacity(0)
            .allowsHitTesting(false)
    }
}

/// The reward chest's button on an iPad: the house's stone, wide enough to stand
/// under the chest and no wider.
struct PadDiaryChestButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(IronroadStyle.gameFont(size: 22))
            .foregroundStyle(IronroadStyle.figure)
            .frame(maxWidth: DiaryCelebrationLayout.chestButtonWidth, minHeight: 54)
            .stoneSurface(IronroadStyle.phoneSelectedTile, border: IronroadStyle.phoneBronze, cornerRadius: 4, seed: 9_661)
            .contentShape(Rectangle())
            .brightness(configuration.isPressed ? -0.06 : 0)
            .padHover(cornerRadius: 4)
    }
}
