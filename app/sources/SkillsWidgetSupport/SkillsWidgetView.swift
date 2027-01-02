import IronroadCore
import SwiftUI

/// The same display-only view is rendered by the extension and the native
/// presentation tests. Fixed widget bounds never require scrolling.
struct SkillsWidgetView: View {
    let snapshot: SkillsWidgetSnapshot?
    let date: Date
    let isLarge: Bool
    var gear: WidgetGear? = .bundled

    var body: some View {
        Group {
            if let snapshot, snapshot.isValid {
                VStack(spacing: isLarge ? 12 : 6) {
                    if isLarge { largeHeader(snapshot) }
                    if isLarge {
                        GeometryReader { geometry in
                            HStack(spacing: 10) {
                                portrait(snapshot).frame(width: geometry.size.width * 0.36)
                                skills(snapshot.orderedSkills, columns: 3, height: geometry.size.height)
                            }
                        }
                    } else if !snapshot.fadingSkills.isEmpty {
                        fadingHeading(snapshot)
                        HStack(spacing: 6) {
                            ForEach(snapshot.fadingSkills.prefix(4), id: \.skill) { row in fadingTile(row) }
                        }
                    } else {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 3), spacing: 5) {
                            headlineTile(snapshot.headline)
                            ForEach(snapshot.lowestSkills, id: \.skill) { row in skillTile(row, compact: false) }
                        }
                    }
                    if let holding = snapshot.holding {
                        HStack(spacing: 7) {
                            Text(holding.title).foregroundStyle(IronroadStyle.figure).minimumScaleFactor(0.7)
                            Text("holds \(holding.count)").foregroundStyle(IronroadStyle.progress).fixedSize()
                            Spacer(minLength: 4)
                            if snapshot.isStale(at: date) { freshness(snapshot).fixedSize() }
                        }
                        .font(IronroadStyle.gameFont(size: 18)).lineLimit(1)
                    } else {
                        freshness(snapshot)
                    }
                }
                .privacySensitive()
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("IRONROAD").font(IronroadStyle.gameFont(size: 24))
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
                .foregroundStyle(IronroadStyle.levelUp)
            Spacer(minLength: 6)
            if !snapshot.fadingSkills.isEmpty {
                Text("\(snapshot.fadingSkills.count) IN ATROPHY").font(IronroadStyle.gameFont(size: 20))
                    .foregroundStyle(IronroadStyle.fadedLevel).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 6)
            }
            let headline = snapshot.headline
            VStack(alignment: .trailing, spacing: 0) {
                Text(HomeHeadline.primaryTitle.uppercased()).font(.system(size: 10, weight: .semibold)).foregroundStyle(IronroadStyle.muted)
                Text(String(headline.primaryValue)).font(IronroadStyle.gameFont(size: 30))
                    .foregroundStyle(IronroadStyle.figure)
                Text("\(HomeHeadline.secondaryTitle) \(headline.secondaryValue)").font(.system(size: 10))
                    .foregroundStyle(IronroadStyle.muted)
            }
        }
    }

    private func portrait(_ snapshot: SkillsWidgetSnapshot) -> some View {
        Group {
            let levels = Dictionary(uniqueKeysWithValues: snapshot.skills.map { ($0.skill, $0.level) })
            let traveller = OwnBody(levels: levels)
            if let slots = snapshot.equippedSlots(at: date), let portrait = gear?.render(traveller, worn: slots) {
                Image(uiImage: UIImage(cgImage: portrait))
                    .resizable().interpolation(.high).scaledToFit()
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

    private func skills(_ rows: [SkillsWidgetRow], columns: Int, height: CGFloat) -> some View {
        // Leave the full footer available even when the saved time spans both columns.
        let count = CGFloat(max(1, (rows.count + columns - 1) / columns))
        let spacing: CGFloat = 4
        let tileHeight = max(0, (height - spacing * (count - 1)) / count)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: spacing), count: columns), spacing: spacing) {
            ForEach(rows, id: \.skill) { row in skillTile(row, compact: true, height: tileHeight) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// How many are fading, and the next to lose a level.
    private func fadingHeading(_ snapshot: SkillsWidgetSnapshot) -> some View {
        let rows = snapshot.fadingSkills
        return HStack(spacing: 6) {
            Text("\(rows.count) IN ATROPHY").font(IronroadStyle.gameFont(size: 22)).foregroundStyle(IronroadStyle.fadedLevel)
            Spacer(minLength: 4)
            // The reading may be days old: a drop already behind it is not news.
            if let first = rows.first(where: { ($0.fading?.dropsAt ?? .distantPast) > date }), let dropsAt = first.fading?.dropsAt {
                FadingArrow(size: 11)
                Text("\(first.skill.displayName), \(FadingDay.name(of: dropsAt, now: date))")
                    .font(IronroadStyle.gameFont(size: 17)).minimumScaleFactor(0.7)
            }
        }
        .lineLimit(1)
    }

    private func fadingTile(_ row: SkillsWidgetRow) -> some View {
        VStack(spacing: 5) {
            HStack(spacing: 3) {
                SkillIcon(skill: row.skill).frame(width: 36, height: 36)
                Text(String(row.level)).font(IronroadStyle.gameFont(size: 24)).lineLimit(1).fixedSize()
                    .foregroundStyle((row.fading?.levelsLost ?? 0) > 0 ? IronroadStyle.fadedLevel : IronroadStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
            }
            GeometryReader { proxy in
                Rectangle().fill(IronroadStyle.rustBar).frame(width: proxy.size.width * row.progress)
            }.frame(height: 3).background(IronroadStyle.rustTrack).padding(.horizontal, 5)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { if let fading = row.fading { FadingStone(skill: row.skill, wear: fading.wear) } }
        .clipShape(RoundedRectangle(cornerRadius: 3))
    }

    private func headlineTile(_ headline: HomeHeadline) -> some View {
        VStack(spacing: 0) {
            Text(HomeHeadline.primaryTitle.uppercased()).font(.system(size: 9, weight: .semibold)).foregroundStyle(IronroadStyle.muted)
            Text(String(headline.primaryValue)).font(IronroadStyle.gameFont(size: 22))
                .foregroundStyle(IronroadStyle.figure)
            Text("\(HomeHeadline.secondaryTitle) \(headline.secondaryValue)").font(.system(size: 8))
                .lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(IronroadStyle.muted)
        }.frame(maxWidth: .infinity).frame(height: 46)
            .background(IronroadStyle.phoneRail, in: RoundedRectangle(cornerRadius: 4))
    }

    private func skillTile(_ row: SkillsWidgetRow, compact: Bool, height: CGFloat = 46) -> some View {
        VStack(spacing: 1) {
            HStack(spacing: 2) {
                SkillIcon(skill: row.skill).frame(width: compact ? 20 : 24, height: compact ? 20 : 24)
                Text(String(row.level)).font(IronroadStyle.gameFont(size: compact ? 23 : 25))
                    .foregroundStyle((row.fading?.levelsLost ?? 0) > 0 ? IronroadStyle.fadedLevel : IronroadStyle.figure)
            }
            if !compact {
                Text(row.skill.displayName).font(.system(size: 9)).lineLimit(1).minimumScaleFactor(0.85)
            }
            GeometryReader { proxy in
                Rectangle().fill(row.fading == nil ? IronroadStyle.phoneProgress : IronroadStyle.rustBar).frame(width: proxy.size.width * row.progress)
            }.frame(height: 2).background(row.fading == nil ? IronroadStyle.inset : IronroadStyle.rustTrack).padding(.horizontal, 5)
        }
        .frame(maxWidth: .infinity).frame(height: height)
        .background {
            if let fading = row.fading { FadingStone(skill: row.skill, wear: fading.wear) } else { IronroadStyle.skillStone }
        }
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(row.fading == nil ? IronroadStyle.skillBevelShade : .clear, lineWidth: 1))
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
    }
}
