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

    init(content: PhoneOutcomeBannerContent, renderIdentity: PhoneOutcomePresentationIdentity,
         open: @escaping () -> Void, dismiss: @escaping () -> Void,
         didRenderCanonical: @escaping (PhoneRenderedOutcome) async -> Void,
         levelUps: PhoneLevelUpSequence? = nil) {
        self.content = content
        self.renderIdentity = renderIdentity
        self.open = open
        self.dismiss = dismiss
        self.didRenderCanonical = didRenderCanonical
        _levelUps = StateObject(wrappedValue: levelUps ?? PhoneLevelUpSequence())
    }

    var body: some View {
        Group {
            if let page = levelUpPage, let notice = try? LevelUpNotificationContent.make(
                eventID: content.id, subject: page.gain.subject, finalLevel: page.gain.after) {
                Button(action: open) {
                    LevelUpNotice(subject: notice.subject, title: notice.title, bodyText: notice.body)
                }
                .accessibilityIdentifier("phone.outcome.banner.open")
            } else {
                Button(action: open) {
                    HStack(spacing: 12) {
                        icon
                            .frame(width: 48, height: 48)
                            .padding(5)
                            .background(IronroadStyle.inset)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(borderColour, lineWidth: 1.5))

                        VStack(alignment: .leading, spacing: 3) {
                            Text(title)
                                .font(IronroadStyle.gameFont(size: 21))
                                .foregroundStyle(titleColour)
                                .lineLimit(1)
                                .minimumScaleFactor(0.68)
                            Text(bodyText)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(IronroadStyle.cream)
                                .multilineTextAlignment(.leading)
                                .lineLimit(2)
                            Text(actionTitle.uppercased())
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
        .overlay(alignment: .topTrailing) {
            Button {
                if let page = levelUpPage {
                    if levelUps.dismissNotice(page) { dismiss() }
                } else {
                    dismiss()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .black))
                    .foregroundStyle(levelUpSubject == nil ? IronroadStyle.muted : LevelUpNotice.ink)
                    .frame(width: 30, height: 30)
            }
            .accessibilityLabel("Dismiss notification")
            .accessibilityIdentifier("phone.outcome.banner.dismiss")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.outcome.banner")
        .onChange(of: levelUpKey, initial: true) { _, key in
            guard let key, celebratedLevelUps.insert(key).inserted else { return }
            feedback.celebrate(.medium)
        }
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
        case .workoutSummary, .correction, .visitorArrival, .diaryTier, .planNudge, nil: IronroadStyle.phoneRail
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
        .accessibilityHidden(true)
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
                .accessibilityHidden(true)
        case .skill(let skill):
            SkillIcon(skill: skill)
        case .fitness:
            LevelUpSubjectIcon(subject: .fitness)
        }
    }
}
