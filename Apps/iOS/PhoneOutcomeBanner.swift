import IronroadCore
import SwiftUI

struct PhoneOutcomeRenderTaskIdentity: Equatable {
    let eventID: String
    let presentation: PhoneOutcomePresentationIdentity
    let isCanonical: Bool
    let canonicalContent: ProgressionInboxItem?

    init(eventID: String, presentation: PhoneOutcomePresentationIdentity,
         isCanonical: Bool, canonicalContent: ProgressionInboxItem? = nil) {
        self.eventID = eventID
        self.presentation = presentation
        self.isCanonical = isCanonical
        self.canonicalContent = canonicalContent
    }
}

struct PhoneOutcomeBanner: View {
    @StateObject private var levelUps: PhoneLevelUpSequence
    @Environment(\.celebrationFeedback) private var feedback
    @Environment(\.shellLayout) private var layout
    private var isPad: Bool { layout.style == .pad }
    /// Level-ups already felt by this banner, keyed by outcome as well as
    /// skill: the view is reused as queued outcomes swap in, so a second
    /// workout raising the same skill must still buzz.
    @State private var celebratedLevelUps: Set<String> = []
    private var levelUpKey: String? {
        levelUpPage.map { "\(content.id):\($0.gain.subject)" }
    }
    let content: PhoneOutcomeBannerContent
    let renderIdentity: PhoneOutcomePresentationIdentity
    let open: () -> Void
    let dismiss: () -> Void
    let didRenderCanonical: (PhoneRenderedOutcome) async -> Void
    /// Whether the feel of this workout's pets is still to come. True once.
    let celebratesPets: () -> Bool

    init(content: PhoneOutcomeBannerContent, renderIdentity: PhoneOutcomePresentationIdentity,
         open: @escaping () -> Void, dismiss: @escaping () -> Void,
         didRenderCanonical: @escaping (PhoneRenderedOutcome) async -> Void,
         celebratesPets: @escaping () -> Bool = { false },
         levelUps: PhoneLevelUpSequence? = nil) {
        self.content = content
        self.renderIdentity = renderIdentity
        self.open = open
        self.dismiss = dismiss
        self.didRenderCanonical = didRenderCanonical
        self.celebratesPets = celebratesPets
        _levelUps = StateObject(wrappedValue: levelUps ?? PhoneLevelUpSequence())
    }

    var body: some View {
        Group {
            if let page = levelUpPage, let notice = notice(for: page) {
                Button(action: open) {
                    // One climbed back to has its words, and no ring, rays or sparks.
                    if notice.isRegained {
                        LevelUpNotice(subject: notice.subject, title: notice.title, bodyText: notice.body)
                    } else {
                        PhoneAnimatedBanner(page: page) { PhoneLevelUpBannerArt(notice: notice, frame: $0) }
                    }
                }
                .accessibilityIdentifier("phone.outcome.banner.open")
            } else if let page = petPage {
                Button(action: open) {
                    PhoneAnimatedBanner(page: page) { PhonePetBannerArt(pet: page.pet, frame: $0) }
                }
                .accessibilityIdentifier("phone.outcome.banner.open")
            } else {
                Button(action: open) {
                    HStack(spacing: 12) {
                        icon
                            .frame(width: isPad ? 44 : 48, height: isPad ? 44 : 48)
                            .padding(isPad ? 7 : 5)
                            .background(IronroadStyle.inset)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(borderColour, lineWidth: 1.5))

                        VStack(alignment: .leading, spacing: 3) {
                            Text(title)
                                .font(IronroadStyle.gameFont(size: isPad ? 22 : 21))
                                .foregroundStyle(titleColour)
                                .lineLimit(1)
                                .minimumScaleFactor(0.68)
                            ShellWords(bodyText, size: PadPanes.Size.small)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(IronroadStyle.cream)
                                .multilineTextAlignment(.leading)
                                .lineLimit(2)
                            ShellWords(actionTitle.uppercased(), size: PadPanes.Size.caption)
                                .font(.system(size: 10, weight: .bold))
                                .tracking(0.9)
                                .foregroundStyle(IronroadStyle.header)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(IronroadStyle.muted)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
                    .stoneSurface(
                        surfaceColour,
                        border: borderColour,
                        cornerRadius: 8,
                        seed: seed,
                        shadow: true
                    )
                }
                .accessibilityIdentifier("phone.outcome.banner.open")
            }
        }
        .buttonStyle(.plain)
        .padHover(cornerRadius: levelUpPage == nil && petPage == nil ? 8 : 0)
        .overlay(alignment: .topTrailing) {
            Button {
                if let page = levelUpPage {
                    if levelUps.dismissNotice(page) { dismiss() }
                } else if let page = petPage {
                    if levelUps.dismissNotice(page) { dismiss() }
                } else {
                    dismiss()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .black))
                    .foregroundStyle(levelUpSubject == nil && petPage == nil ? IronroadStyle.muted : LevelUpNotice.ink)
                    .frame(width: 30, height: 30)
                    .frame(width: isPad ? 44 : 30, height: isPad ? 44 : 30, alignment: .topTrailing)
                    .contentShape(Rectangle())
            }
            .padHover()
            .accessibilityIdentifier("phone.outcome.banner.dismiss")
        }
        .containerIdentifier("phone.outcome.banner")
        .onChange(of: levelUpKey, initial: true) { _, key in
            guard let key, let page = levelUpPage, celebratedLevelUps.insert(key).inserted else { return }
            feedback.celebrate(notice(for: page)?.isRegained == true ? .small : .forLevel(page.gain.after))
        }
        .modifier(FeelsPetWin(isShown: petPage != nil, celebrates: celebratesPets))
        .task(id: renderTaskIdentity) {
            if let item = content.item {
                if case .outcome(let outcome) = item { levelUps.activate(outcome, identity: renderIdentity) }
                await Task.yield()
                guard !Task.isCancelled else { return }
                await didRenderCanonical(.init(item: item, identity: renderIdentity))
            }
        }
    }

    private var renderTaskIdentity: PhoneOutcomeRenderTaskIdentity {
        let canonical = content.item
        return .init(eventID: content.id, presentation: renderIdentity, isCanonical: canonical != nil,
                     canonicalContent: canonical)
    }

    private var levelUpSubject: LevelUpSubject? {
        content.item.flatMap { PhoneLevelUpSequence.gains(in: $0).first?.subject }
    }

    private var levelUpPage: PhoneLevelUpSequence.Page? {
        guard case .canonical(let outcome) = content else { return nil }
        return levelUps.page(for: outcome, identity: renderIdentity)
    }

    private func notice(for page: PhoneLevelUpSequence.Page) -> LevelUpNotificationPreview? {
        guard case .canonical(let outcome) = content else { return nil }
        return (try? LevelUpNotificationContent.notices(for: outcome))?.first { $0.subject == page.gain.subject }
    }

    /// Once no level is left, and at once for a workout that raised none.
    private var petPage: PhoneLevelUpSequence.PetPage? {
        guard case .canonical(let outcome) = content else { return nil }
        return levelUps.petPage(for: outcome, identity: renderIdentity)
    }

    @ViewBuilder
    private var icon: some View {
        switch content {
        case .canonical(let outcome):
            PhoneOutcomeIcon(token: outcome.presentation.iconToken)
        case .correction(let correction):
            PhoneOutcomeIcon(token: correction.presentation.iconToken)
        case .decayDigest(let digest):
            PhoneOutcomeIcon(token: digest.presentation.iconToken)
        case .connectionRequired(_, let envelope):
            PhoneOutcomeFallbackIcon(envelope: envelope)
        }
    }

    private var title: String {
        switch content {
        case .canonical(let outcome): outcome.presentation.title
        case .correction(let correction): correction.presentation.title
        case .decayDigest(let digest): digest.presentation.title
        case .connectionRequired(_, let envelope): envelope.title
        }
    }

    private var bodyText: String {
        switch content {
        case .canonical(let outcome): outcome.presentation.body
        case .correction(let correction): correction.presentation.body
        case .decayDigest(let digest): digest.presentation.body
        case .connectionRequired(_, let envelope): envelope.body
        }
    }

    private var actionTitle: String {
        switch content {
        case .canonical(let outcome): outcome.presentation.actionTitle
        case .correction(let correction): correction.presentation.actionTitle
        case .decayDigest(let digest): digest.presentation.actionTitle
        case .connectionRequired: "Connect to view the full result"
        }
    }

    private var category: WorkoutOutcomePresentationCategory? {
        content.item?.presentation.category
    }

    private var surfaceColour: Color {
        switch category {
        case .levelUp: IronroadStyle.phoneSelectedTile
        case .rewardReady, .equipmentFound: Color(red: 0.20, green: 0.14, blue: 0.06)
        case .decayWarning: Color(red: 0.19, green: 0.08, blue: 0.06)
        case .workoutSummary, .correction, .visitorArrival, .diaryTier, .planNudge, .bonusWeekend, nil: IronroadStyle.phoneRail
        }
    }

    private var titleColour: Color {
        switch category {
        case .decayWarning: IronroadStyle.decayText
        case .correction: IronroadStyle.cream
        default: IronroadStyle.figure
        }
    }

    private var borderColour: Color {
        category == .levelUp ? IronroadStyle.levelUp : IronroadStyle.phoneBronze
    }

    private var seed: UInt64 {
        UInt64(content.id.utf8.reduce(0) { ($0 &* 31) &+ UInt64($1) })
    }
}

/// Finite, deterministic decoration geometry. The filled ring remains after
/// the brief pixel burst; neither this frame nor the animation consumes a page.
struct PhoneLevelUpBannerFrame {
    static let duration: TimeInterval = 1.1
    let elapsed: TimeInterval

    init(elapsed: TimeInterval) {
        self.elapsed = elapsed.isFinite ? min(Self.duration, max(0, elapsed)) : 0
    }

    var ringFill: Double { min(1, elapsed / 0.55) }
    var burstOpacity: Double { min(1, elapsed / 0.12, (Self.duration - elapsed) / 0.5) }

    func rays(width: CGFloat) -> [CGRect] {
        guard burstOpacity > 0, width.isFinite, width >= 2 else { return [] }
        var cells: [CGRect] = []
        for ray in 0..<11 {
            let origin = width * (0.08 + CGFloat(ray) * 0.084)
            let slope = CGFloat(ray - 5) / 5
            let steps = min(10 - abs(ray - 5), Int(elapsed / 0.3 * 10))
            for step in 0..<max(0, steps) {
                let x = (origin + slope * CGFloat(step) * 2).rounded(.down)
                cells.append(CGRect(x: min(width - 2, max(0, (x / 2).rounded() * 2)),
                                    y: 22 - CGFloat(step) * 2, width: 2, height: 2))
            }
        }
        return cells
    }

    func sparks(size: CGSize) -> [CGRect] {
        guard burstOpacity > 0, size.width.isFinite, size.height.isFinite,
              size.width >= 6, size.height >= 6 else { return [] }
        return (0..<3).flatMap { spark in
            let x = min(size.width - 4, max(2, size.width - 6 - CGFloat(spark % 2) * 8))
            let y = min(size.height - 4, max(2, size.height * (0.47 + CGFloat(spark) * 0.14) - CGFloat(elapsed) * 4))
            let centre = CGPoint(x: (x / 2).rounded(.down) * 2, y: (y / 2).rounded(.down) * 2)
            return [CGPoint.zero, CGPoint(x: -2, y: 0), CGPoint(x: 2, y: 0),
                    CGPoint(x: 0, y: -2), CGPoint(x: 0, y: 2)].map {
                CGRect(x: centre.x + $0.x, y: centre.y + $0.y, width: 2, height: 2)
            }
        }
    }
}

typealias PhoneLevelUpBannerAnimationState = PhoneBannerAnimationState<PhoneLevelUpSequence.Page>

/// The actual canonical Page includes event facts and account/render identity.
/// Tokens prevent a cancelled old task from finishing or clearing a newer run.
struct PhoneBannerAnimationState<Page: Equatable> {
    private var page: Page?
    private var token: UUID?
    private var startedAt: Date = .distantPast
    private var finished = false

    mutating func start(page: Page, at date: Date) -> UUID {
        let token = UUID()
        self.page = page
        self.token = token
        startedAt = date
        finished = false
        return token
    }

    mutating func finish(token: UUID) {
        guard self.token == token else { return }
        finished = true
    }

    mutating func cancel(token: UUID) {
        guard self.token == token else { return }
        self.token = nil
        page = nil
    }

    func isAnimating(page: Page) -> Bool {
        self.page == page && token != nil && !finished
    }

    func elapsed(page: Page, at date: Date) -> TimeInterval {
        guard self.page == page, token != nil else { return 0 }
        return finished ? PhoneLevelUpBannerFrame.duration : date.timeIntervalSince(startedAt)
    }
}

private struct PhoneAnimatedBanner<Page: Equatable, Art: View>: View {
    let page: Page
    @ViewBuilder let art: (PhoneLevelUpBannerFrame) -> Art
    @State private var animation = PhoneBannerAnimationState<Page>()
    /// A picture of one moment (contract).
    @Environment(\.workoutMoment) private var moment

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animation.isAnimating(page: page))) { context in
            art(PhoneLevelUpBannerFrame(elapsed: moment ?? animation.elapsed(page: page, at: context.date)))
        }
        .task(id: page) {
            let token = animation.start(page: page, at: .now)
            do {
                try await Task.sleep(for: .seconds(PhoneLevelUpBannerFrame.duration))
            } catch {
                animation.cancel(token: token)
                return
            }
            guard !Task.isCancelled else {
                animation.cancel(token: token)
                return
            }
            animation.finish(token: token)
        }
        .onDisappear { animation = .init() }
    }
}

/// Reuse the exact static notification parchment/icon/copy; only this phone
/// banner call site receives the noninteractive ring, top rays and end sparks.
struct PhoneLevelUpBannerArt: View {
    let notice: LevelUpNotificationPreview
    let frame: PhoneLevelUpBannerFrame

    var body: some View {
        LevelUpNotice(subject: notice.subject, title: notice.title, bodyText: notice.body)
            .modifier(PhoneBannerDecoration(frame: frame))
    }
}

/// A won pet's banner: the levels' own, with the little pet at the foot of its skill.
struct PhonePetBannerArt: View {
    let pet: Skill
    let frame: PhoneLevelUpBannerFrame

    var body: some View {
        LevelUpNotice(subject: .skill(pet), title: PetWinPresentation.title(pet), bodyText: PetWinPresentation.note(pets: 1))
            .modifier(PhoneBannerDecoration(frame: frame))
            .overlay(alignment: .leading) {
                // `LevelUpNotice`'s unchanged 18 pt inset and 44 pt icon.
                Color.clear.frame(width: 44, height: 44)
                    .overlay(alignment: .bottomTrailing) { PixelIcon(rows: InterfacePixelArt.pet).frame(width: 24, height: 24) }
                    .padding(.leading, 18)
                    .allowsHitTesting(false)
            }
    }
}

/// The ring round the picture, the rays above and the sparks at the far end.
private struct PhoneBannerDecoration: ViewModifier {
    let frame: PhoneLevelUpBannerFrame

    func body(content: Content) -> some View {
        content
            .background(alignment: .top) {
                Canvas { context, size in
                    for cell in frame.rays(width: size.width) {
                        context.fill(Path(cell), with: .color(IronroadStyle.levelUp.opacity(frame.burstOpacity)))
                    }
                }
                .frame(height: 24)
                .offset(y: -24)
                .allowsHitTesting(false)
            }
            .overlay {
                GeometryReader { geometry in
                    // LevelUpNotice's unchanged 18 pt inset and 44 pt icon.
                    Circle().trim(from: 0, to: CGFloat(frame.ringFill))
                        .stroke(IronroadStyle.levelUp, lineWidth: 1.6)
                        .rotationEffect(.degrees(-90))
                        .frame(width: 54, height: 54)
                        .position(x: 40, y: geometry.size.height / 2)
                    Canvas { context, size in
                        for cell in frame.sparks(size: size) {
                            context.fill(Path(cell), with: .color(IronroadStyle.levelUp.opacity(frame.burstOpacity)))
                        }
                    }
                }
                .allowsHitTesting(false)
            }
    }
}

struct PhoneOutcomeFallbackIcon: View {
    let envelope: CachedNotificationEnvelope?

    var body: some View {
        Group {
            if let subject = envelope?.levelUpPreview?.subject {
                LevelUpSubjectIcon(subject: subject)
                    .accessibilityIdentifier("phone.outcome.fallback.icon.\(subject.rawValue)")
            } else {
                Image("NavLog")
                    .resizable()
                    .interpolation(.none)
                    .scaledToFit()
                    .accessibilityIdentifier("phone.outcome.fallback.icon.generic")
            }
        }
    }
}

struct PhoneOutcomeIcon: View {
    let token: WorkoutOutcomeIconToken

    var body: some View {
        switch token {
        case .adventureLog:
            Image("NavLog")
                .resizable()
                .interpolation(.none)
                .scaledToFit()
        case .skill(let skill):
            SkillIcon(skill: skill)
        case .fitness:
            LevelUpSubjectIcon(subject: .fitness)
        }
    }
}
