import IronroadCore
import Foundation
import SwiftUI

/// A lifting skill's lifts, replacing the "History unavailable" panel a
/// lifting skill's detail screen showed before `sh-skill-records`
/// (`design/concepts/records/2026-09-22-1-skill-lifts.png`).
struct PhoneSkillLiftsSection: View {
    let skill: Skill
    @ObservedObject var model: PhoneSkillLiftsViewModel
    @State private var filter: SkillLiftsFilter = .all

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header

            if let payload = model.payload {
                if let statusLine = LiftRecordCopy.historyStatus(payload.history) {
                    Text(statusLine)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(IronroadStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }

                filterBar(payload)

                let rows = SkillLiftsPresentation.rows(payload, filter: filter)
                let lifts = filteredLifts(payload)
                if rows.isEmpty {
                    Text(LiftRecordCopy.neverTried)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(IronroadStyle.muted)
                        .padding(.vertical, 6)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(zip(rows, lifts)), id: \.0.id) { row, lift in
                            liftRow(row, lift: lift)
                            if row.id != rows.last?.id {
                                Divider().overlay(IronroadStyle.phoneBronze.opacity(0.35))
                            }
                        }
                    }
                }
            } else if model.isLoading {
                loadingPanel
            } else if let errorMessage = model.errorMessage {
                unavailablePanel(errorMessage)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(
            IronroadStyle.phoneFrame,
            border: IronroadStyle.phoneBronze,
            cornerRadius: 5,
            seed: skill.designSeed &+ 2_700
        )
        .accessibilityIdentifier("phone.skill.\(skill.rawValue).lifts")
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(LiftRecordCopy.listHeading(skill.displayName))
                .font(IronroadStyle.gameFont(size: 18))
                .foregroundStyle(IronroadStyle.figure)
            Spacer(minLength: 8)
            if let payload = model.payload {
                Text(LiftRecordCopy.triedSummary(tried: payload.tried, total: payload.total))
                    .font(.system(size: 9, weight: .heavy))
                    .tracking(0.5)
                    .foregroundStyle(IronroadStyle.header)
            }
        }
    }

    private func filterBar(_ payload: SkillLiftsPayload) -> some View {
        HStack(spacing: 6) {
            ForEach(SkillLiftsFilter.allCases, id: \.self) { candidate in
                Button {
                    filter = candidate
                } label: {
                    Text(SkillLiftsPresentation.filterLabel(candidate, payload: payload))
                        .font(.system(size: 10, weight: .heavy))
                        .tracking(0.4)
                        .foregroundStyle(filter == candidate ? IronroadStyle.figure : IronroadStyle.muted)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .stoneSurface(
                            filter == candidate ? IronroadStyle.phoneSelectedTile : IronroadStyle.phoneRail,
                            border: IronroadStyle.phoneBronze.opacity(filter == candidate ? 1 : 0.55),
                            cornerRadius: 3,
                            seed: skill.designSeed &+ 2_710 &+ UInt64(SkillLiftsFilter.allCases.firstIndex(of: candidate) ?? 0)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.skill.\(skill.rawValue).lifts.filter.\(identifier(candidate))")
            }
        }
    }

    @ViewBuilder
    private func liftRow(_ row: SkillLiftRow, lift: LiftRecordPayload) -> some View {
        if row.isTried {
            NavigationLink {
                PhoneLiftRecordScreen(record: lift, skill: skill)
                    .phoneShellNavigationDepth(PhoneShellNavigationDepth.secondPush)
            } label: {
                liftRowContent(row)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(rowIdentifier(row))
        } else {
            liftRowContent(row)
                .opacity(0.45)
                .accessibilityIdentifier(rowIdentifier(row))
        }
    }

    private func liftRowContent(_ row: SkillLiftRow) -> some View {
        PhoneLiftRowContent(row: row, skill: skill)
    }

    private var loadingPanel: some View {
        HStack(spacing: 9) {
            ProgressView().controlSize(.small).tint(IronroadStyle.figure)
            Text(LiftRecordCopy.loading)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(IronroadStyle.muted)
        }
        .padding(.vertical, 8)
    }

    private func unavailablePanel(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(LiftRecordCopy.unavailableTitle)
                .font(.system(size: 11, weight: .heavy))
                .foregroundStyle(IronroadStyle.lagging)
            Text(message)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(IronroadStyle.muted)
            Button {
                Task { await model.refresh() }
            } label: {
                Text("TRY AGAIN")
                    .font(IronroadStyle.gameFont(size: 13))
                    .foregroundStyle(IronroadStyle.figure)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
    }

    private func filteredLifts(_ payload: SkillLiftsPayload) -> [LiftRecordPayload] {
        switch filter {
        case .all: payload.lifts
        case .logged: payload.lifts.filter { $0.sessions > 0 }
        case .never: payload.lifts.filter { $0.sessions == 0 }
        }
    }

    private func rowIdentifier(_ row: SkillLiftRow) -> String {
        "phone.skill.\(skill.rawValue).lift.\(row.id.replacingOccurrences(of: " ", with: "-"))"
    }

    private func identifier(_ filter: SkillLiftsFilter) -> String {
        switch filter {
        case .all: "all"
        case .logged: "logged"
        case .never: "never"
        }
    }
}

/// The diary mark itself (it-diaries-polish task 3, owner request 28 Sep
/// 2026): the Challenges tab's own icon, miniaturised, on a lift where
/// training it would tick or advance an unfinished, non-struck diary task
/// — Hades' Fated List treatment, so the link to Challenges is obvious at a
/// glance. The exact asset `ShellDestination.quests.navigationAssetName`
/// ("NavQuests") draws on the tab bar, pixel-crisp the same way
/// (`PhoneNavigationIcon`, `PhoneRootScreen.swift`). Shared by the Log
/// tab's Lifts-list row and a lift record's "Counts towards" heading.
struct DiaryMarkIcon: View {
    var size: CGFloat = 17
    let identifier: String

    var body: some View {
        Image(ShellDestination.quests.navigationAssetName)
            .resizable()
            .renderingMode(.original)
            .interpolation(.none)
            .antialiased(false)
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityLabel(DiaryCopy.diaryMarkAccessibilityLabel)
            .accessibilityIdentifier(identifier)
    }
}

/// One lift row's content — picture, name, its equipment marks and best
/// text, and the lifetime count on the right — shared between a skill's own
/// lifts list (`PhoneSkillLiftsSection`, above) and the Log tab's merged
/// Lifts view (`PhoneLogLiftsSection`, plan sh-log-lifts), which additionally
/// shows the lift's skill name as `subtitle`. Never a `NavigationLink` on its
/// own: each caller wraps this in its own link so the two screens can push
/// with their own accessibility identifiers.
struct PhoneLiftRowContent: View {
    let row: SkillLiftRow
    let skill: Skill
    var subtitle: String?
    /// Hades' Fated List treatment (it-diaries-polish task 3): a small
    /// scroll glyph in diary gold on a lift where training it would tick or
    /// advance an unfinished, non-struck diary task. False on every row not
    /// sourced from the Log tab's Lifts list.
    var diaryMark: Bool = false

    var body: some View {
        HStack(spacing: 10) {
            picture
                .frame(width: 46, height: 46)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(row.name)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(IronroadStyle.cream)
                        .lineLimit(1)
                    if diaryMark {
                        DiaryMarkIcon(identifier: "phone.log.lifts.lift.diary-mark")
                    }
                }
                if let subtitle {
                    Text(subtitle.uppercased())
                        .font(.system(size: 9, weight: .heavy))
                        .tracking(0.4)
                        .foregroundStyle(IronroadStyle.header)
                        .lineLimit(1)
                }
                if !row.marks.isEmpty || row.bestText != nil {
                    HStack(spacing: 5) {
                        ForEach(row.marks, id: \.self) { mark in
                            Text(mark)
                                .font(.system(size: 8, weight: .heavy))
                                .foregroundStyle(IronroadStyle.header)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 2)
                                        .stroke(IronroadStyle.phoneBronze.opacity(0.7), lineWidth: 1)
                                }
                        }
                        if let bestText = row.bestText {
                            Text(bestText)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(IronroadStyle.muted)
                        }
                    }
                }
            }

            Spacer(minLength: 6)

            VStack(alignment: .trailing, spacing: -2) {
                Text(row.countText)
                    .font(IronroadStyle.gameFont(size: 20))
                    .foregroundStyle(IronroadStyle.figure)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(row.countCaption.uppercased())
                    .font(.system(size: 8, weight: .heavy))
                    .tracking(0.4)
                    .foregroundStyle(IronroadStyle.header)
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var picture: some View {
        if let assetName = row.pictureTemplateIDs.compactMap({ ExercisePicture.assetName(templateID: $0) }).first {
            ExercisePictureImage(assetName: assetName)
                .padding(3)
                .frame(width: 46, height: 46)
                .skillTileSurface(colour: IronroadStyle.skillStone, seed: skill.designSeed &+ 2_720, cornerCut: 5)
        } else {
            RoundedRectangle(cornerRadius: 4)
                .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .foregroundStyle(IronroadStyle.phoneBronze.opacity(0.5))
                .frame(width: 46, height: 46)
        }
    }
}

/// Mirrors `PhoneSkillLedgerViewModel`'s generation-counted refresh over
/// configuration changes; the screen owns and drives one instance the same
/// way it already drives the XP ledger's.
@MainActor
final class PhoneSkillLiftsViewModel: ObservableObject {
    @Published private(set) var payload: SkillLiftsPayload?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private let skill: Skill
    private let settings: ConnectionSettings
    private var refreshGeneration = 0
    private var activeConfigurationVersion: Int?

    init(skill: Skill, settings: ConnectionSettings) {
        self.skill = skill
        self.settings = settings
    }

    func refresh() async {
        refreshGeneration &+= 1
        let generation = refreshGeneration
        let configurationVersion = settings.configurationVersion

        if activeConfigurationVersion != configurationVersion {
            payload = nil
            errorMessage = nil
            activeConfigurationVersion = configurationVersion
        }

        guard let configuration = settings.configuration else {
            errorMessage = LiftRecordCopy.unavailableMessage
            isLoading = false
            return
        }

        isLoading = true
        do {
            let response = try await SkillsAPIClient(
                baseURL: configuration.url,
                readKey: configuration.key
            ).skillLifts(for: skill)
            guard generation == refreshGeneration,
                  configurationVersion == settings.configurationVersion
            else { return }
            guard response.skill == skill else { throw SkillsAPIError.malformedResponse }
            payload = response
            errorMessage = nil
        } catch {
            guard generation == refreshGeneration else { return }
            errorMessage = LiftRecordCopy.unavailableMessage
        }

        if generation == refreshGeneration {
            isLoading = false
        }
    }
}
