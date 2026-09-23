import IronroadCore
import SwiftUI
import WidgetKit

/// A chosen skill, total level or the current lowest skill, drawn with the
/// same token, art bounds and tint handling as the Power complication.
struct WatchSkillComplicationView: View {
    let choice: WatchSkillComplicationChoice
    let reading: WatchSkillComplicationReading?
    let date: Date
    let family: WidgetFamily

    // Total level reaches four digits; grouping separators would not fit a slot.
    private var value: String { reading.map { String($0.value) } ?? "—" }
    private var stale: Bool { reading?.isStale(at: date) ?? false }
    /// Lowest skill shows whichever skill is lowest in the reading.
    private var skill: Skill? { reading?.skill ?? choice.skill }
    private var asset: String { skill?.assetName ?? WatchSkillComplicationChoice.totalLevelAsset }

    private var symbol: String {
        switch choice {
        case .totalLevel: "sum"
        case .lowestSkill: "arrow.down"
        default: "chart.bar.fill"
        }
    }

    /// Inline slots cannot show the skill art, so they carry a short name.
    private var inlineName: String {
        choice == .totalLevel ? "Total" : skill?.displayName ?? choice.title
    }

    private var accessibilityText: String {
        guard let reading else { return "\(choice.title) unavailable. Open Ironroad to connect and refresh." }
        let fact = switch choice {
        case .totalLevel: "Total level, \(reading.value)"
        case .lowestSkill: "Lowest skill, \(skill?.displayName ?? ""), level \(reading.value)"
        default: "\(choice.title), level \(reading.value)"
        }
        return "\(fact). \(stale ? "Last known reading. " : "")Updated \(reading.updatedAt.formatted(date: .abbreviated, time: .shortened))."
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                Label {
                    HStack(spacing: 3) {
                        Text("\(inlineName) \(value)")
                        if stale { Image(systemName: "clock").font(.caption2) }
                    }
                } icon: {
                    Image(systemName: symbol)
                }.foregroundStyle(.white).widgetAccentable()
            case .accessoryRectangular:
                HStack(spacing: 12) {
                    icon.frame(width: 32, height: 32)
                    Text(value).font(.system(size: 34, weight: .bold, design: .rounded))
                        .lineLimit(1).minimumScaleFactor(0.55).foregroundStyle(.white).widgetAccentable()
                    if let progress = reading?.progress {
                        ProgressView(value: progress).tint(WatchComplicationStyle.gold).widgetAccentable()
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            default:
                WatchComplicationSlot { side in
                    WatchComplicationIconValue(side: side, value: value) { icon }
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            if stale && family != .accessoryInline {
                Image(systemName: "clock").font(.system(size: 8, weight: .bold)).padding(1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .widgetURL(WatchSkillComplicationChoice.url)
        .containerBackground(for: .widget) { Color.black }
    }

    private var icon: some View {
        WatchComplicationIcon(symbol: symbol) { [asset] in
            WatchComplicationArtwork.image(asset: asset, monochrome: $0)
        }
    }
}
