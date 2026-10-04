import IronroadCore
import SwiftUI

/// The same display-only view is rendered by the extension and the native
/// presentation tests. Fixed widget bounds never require scrolling.
struct SkillsWidgetView: View {
    let snapshot: SkillsWidgetSnapshot?
    let date: Date
    let isLarge: Bool

    var body: some View {
        Group {
            if let snapshot, snapshot.isValid {
                VStack(spacing: isLarge ? 12 : 6) {
                    if isLarge { largeHeader(snapshot) }
                    if isLarge {
                        GeometryReader { geometry in
                            HStack(spacing: 10) {
                                portrait(snapshot).frame(width: geometry.size.width * 0.36)
                                skills(snapshot.orderedSkills, columns: 3, compact: true)
                            }
                        }
                    } else {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 3), spacing: 5) {
                            headlineTile(snapshot.headline)
                            ForEach(snapshot.lowestSkills, id: \.skill) { row in skillTile(row, compact: false) }
                        }
                    }
                    freshness(snapshot)
                }
                .privacySensitive()
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("IRONROAD").font(IronroadStyle.gameFont(size: 24)).dynamicTypeSize(.large)
                        .foregroundStyle(IronroadStyle.levelUp)
                    Text("Your skills, at a glance.").font(.system(size: 14, weight: .semibold))
                    Text("Open Ironroad to load your character.").font(.system(size: 11))
                        .foregroundStyle(IronroadStyle.muted)
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .foregroundStyle(IronroadStyle.cream)
        .accessibilityIdentifier(isLarge ? "widget.skills.large" : "widget.skills.medium")
    }

    private func largeHeader(_ snapshot: SkillsWidgetSnapshot) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text("IRONROAD").font(IronroadStyle.gameFont(size: 26))
                .dynamicTypeSize(.large).foregroundStyle(IronroadStyle.levelUp)
            Spacer(minLength: 6)
            let headline = snapshot.headline
            VStack(alignment: .trailing, spacing: 0) {
                Text(HomeHeadline.primaryTitle.uppercased()).font(.system(size: 10, weight: .semibold)).foregroundStyle(IronroadStyle.muted)
                Text(String(headline.primaryValue)).font(IronroadStyle.gameFont(size: 30))
                    .dynamicTypeSize(.large).foregroundStyle(IronroadStyle.figure)
                Text("\(HomeHeadline.secondaryTitle) \(headline.secondaryValue)").font(.system(size: 10))
                    .foregroundStyle(IronroadStyle.muted)
            }.accessibilityElement(children: .ignore)
                .accessibilityLabel(Self.label(headline))
        }
    }

    private func portrait(_ snapshot: SkillsWidgetSnapshot) -> some View {
        Group {
            if let portrait = snapshot.portrait(at: date) {
                Image(portrait.rawValue).resizable().interpolation(.none).scaledToFit()
                    .accessibilityLabel(portrait.description)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "person.crop.rectangle").font(.system(size: 30))
                    Text("Appearance unavailable").font(.system(size: 11))
                        .multilineTextAlignment(.center)
                }.foregroundStyle(IronroadStyle.muted)
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black, in: RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(IronroadStyle.skillBevelShade, lineWidth: 1))
    }

    private func skills(_ rows: [SkillsWidgetRow], columns: Int, compact: Bool) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: columns), spacing: 5) {
            ForEach(rows, id: \.skill) { row in skillTile(row, compact: compact) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func headlineTile(_ headline: HomeHeadline) -> some View {
        VStack(spacing: 0) {
            Text(HomeHeadline.primaryTitle.uppercased()).font(.system(size: 9, weight: .semibold)).foregroundStyle(IronroadStyle.muted)
            Text(String(headline.primaryValue)).font(IronroadStyle.gameFont(size: 22)).dynamicTypeSize(.large)
                .foregroundStyle(IronroadStyle.figure)
            Text("\(HomeHeadline.secondaryTitle) \(headline.secondaryValue)").font(.system(size: 8))
                .lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(IronroadStyle.muted)
        }.frame(maxWidth: .infinity).frame(height: 46)
            .background(IronroadStyle.phoneRail, in: RoundedRectangle(cornerRadius: 4))
            .accessibilityElement(children: .ignore).accessibilityLabel(Self.label(headline))
    }

    /// VoiceOver reads the same order the eye does: Power, then Total.
    private static func label(_ headline: HomeHeadline) -> String {
        "\(HomeHeadline.primaryTitle) \(headline.primaryValue), \(HomeHeadline.secondaryTitle) \(headline.secondaryValue)"
    }

    private func skillTile(_ row: SkillsWidgetRow, compact: Bool) -> some View {
        VStack(spacing: 1) {
            HStack(spacing: 2) {
                SkillIcon(skill: row.skill).frame(width: compact ? 20 : 24, height: compact ? 20 : 24)
                Text(String(row.level)).font(IronroadStyle.gameFont(size: compact ? 23 : 25))
                    .dynamicTypeSize(.large).foregroundStyle(IronroadStyle.figure)
            }
            if !compact {
                Text(row.skill.displayName).font(.system(size: 9)).lineLimit(1).minimumScaleFactor(0.85)
            }
            GeometryReader { proxy in
                Rectangle().fill(IronroadStyle.phoneProgress).frame(width: proxy.size.width * row.progress)
            }.frame(height: 2).background(IronroadStyle.inset).padding(.horizontal, 5)
        }
        .frame(maxWidth: .infinity).frame(height: compact ? 42 : 46)
        .background(IronroadStyle.skillStone, in: RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(IronroadStyle.skillBevelShade, lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.skill.displayName), level \(row.level)")
        .accessibilityValue(row.level == LevelCurve.maximumLevel
            ? "Maximum level" : "\(Int(row.progress * 100)) per cent to the next level")
    }

    private func freshness(_ snapshot: SkillsWidgetSnapshot) -> some View {
        HStack(spacing: 4) {
            if snapshot.isStale(at: date) {
                Image(systemName: "clock.arrow.circlepath")
                Text("Last saved")
            } else { Text("Updated") }
            Text(snapshot.updatedAt, style: .relative)
            Spacer(minLength: 0)
        }.font(.system(size: 10)).foregroundStyle(IronroadStyle.muted)
            .accessibilityElement(children: .combine)
    }
}
