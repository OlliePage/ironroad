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
    let content: PhoneOutcomeBannerContent
    let renderIdentity: PhoneOutcomePresentationIdentity
    let open: () -> Void
    let dismiss: () -> Void
    let didRenderCanonical: (PhoneRenderedOutcome) async -> Void

    var body: some View {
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
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .black))
                    .foregroundStyle(IronroadStyle.muted)
                    .frame(width: 30, height: 30)
            }
            .accessibilityLabel("Dismiss notification")
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("phone.outcome.banner")
        .task(id: renderTaskIdentity) {
            if let item = content.item {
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

    @ViewBuilder
    private var icon: some View {
        switch content {
        case .canonical(let outcome):
            PhoneOutcomeIcon(token: outcome.presentation.iconToken)
        case .correction(let correction):
            PhoneOutcomeIcon(token: correction.presentation.iconToken)
        case .connectionRequired:
            Image("NavLog")
                .resizable()
                .interpolation(.none)
                .scaledToFit()
                .accessibilityHidden(true)
        }
    }

    private var title: String {
        switch content {
        case .canonical(let outcome): outcome.presentation.title
        case .correction(let correction): correction.presentation.title
        case .connectionRequired(_, let envelope): envelope.title
        }
    }

    private var bodyText: String {
        switch content {
        case .canonical(let outcome): outcome.presentation.body
        case .correction(let correction): correction.presentation.body
        case .connectionRequired(_, let envelope): envelope.body
        }
    }

    private var actionTitle: String {
        switch content {
        case .canonical(let outcome): outcome.presentation.actionTitle
        case .correction(let correction): correction.presentation.actionTitle
        case .connectionRequired: "Connect to view the full result"
        }
    }

    private var category: WorkoutOutcomePresentationCategory? {
        content.item?.presentation.category
    }

    private var surfaceColour: Color {
        switch category {
        case .levelUp: IronroadStyle.phoneSelectedTile
        case .rewardReady: Color(red: 0.20, green: 0.14, blue: 0.06)
        case .decayWarning: Color(red: 0.19, green: 0.08, blue: 0.06)
        case .workoutSummary, .correction, nil: IronroadStyle.phoneRail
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
        }
    }
}
