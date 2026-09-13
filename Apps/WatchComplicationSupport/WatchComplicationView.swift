import SwiftUI
import UIKit
import WidgetKit

/// WidgetKit archives the source bitmap, even when SwiftUI lays it out in a
/// tiny frame. Bound the actual pixels before passing artwork to the widget.
@MainActor
enum WatchComplicationArtwork {
    static let maximumPixelSize = 56 // Largest icon: 28 points on a 2x Watch.
    private static let images: [WatchComplicationMetric: CGImage] = Dictionary(
        uniqueKeysWithValues: WatchComplicationMetric.allCases.compactMap { metric in
            guard let source = UIImage(named: metric.asset)?.cgImage,
                  let context = CGContext(data: nil, width: maximumPixelSize, height: maximumPixelSize,
                    bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            let scale = min(CGFloat(maximumPixelSize) / CGFloat(source.width),
                            CGFloat(maximumPixelSize) / CGFloat(source.height))
            let width = CGFloat(source.width) * scale
            let height = CGFloat(source.height) * scale
            context.interpolationQuality = .none
            context.draw(source, in: CGRect(x: (CGFloat(maximumPixelSize) - width) / 2,
                y: (CGFloat(maximumPixelSize) - height) / 2, width: width, height: height))
            return context.makeImage().map { (metric, $0) }
        })

    static func image(for metric: WatchComplicationMetric) -> CGImage? { images[metric] }
}

struct WatchComplicationView: View {
    let metric: WatchComplicationMetric
    let reading: WatchComplicationReading?
    let date: Date
    let family: WidgetFamily
    @Environment(\.widgetRenderingMode) private var renderingMode
    private let gold = Color(red: 0.93, green: 0.72, blue: 0.34)

    private var value: String {
        reading.map { $0.value.formatted(.number.notation(.compactName)) } ?? "—"
    }
    private var stale: Bool { reading?.isStale(for: metric, at: date) ?? false }
    private var accessibilityText: String {
        guard let reading else { return "\(metric.title) unavailable. Open Ironroad to connect and refresh." }
        let suffix = metric == .energy ? " out of 100" : ""
        return "\(metric.title), \(reading.value)\(suffix). \(stale ? "Last known reading. " : "")Updated \(reading.updatedAt.formatted(date: .abbreviated, time: .shortened))."
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                Label("\(metric.title) \(value)", systemImage: stale ? "clock" : metric.symbol)
            case .accessoryCorner:
                Text(value).font(.system(.title2, design: .rounded, weight: .semibold))
                    .minimumScaleFactor(0.6).lineLimit(1)
                    .widgetCurvesContent()
                    .widgetLabel {
                        if let reading, metric != .kinetics {
                            Gauge(value: reading.progress ?? 0) {
                                Text(stale ? "\(metric.title) · Earlier" : metric.title)
                            }.tint(gold)
                        } else { Text(stale ? "\(metric.title) · Earlier" : metric.title) }
                    }
            case .accessoryRectangular:
                HStack(spacing: 7) {
                    icon.frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(metric.title).font(.caption).foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                            Text(value).font(.system(.title3, design: .rounded, weight: .bold))
                                .foregroundStyle(gold).widgetAccentable()
                        }
                        if let reading {
                            if metric == .energy {
                                ProgressView(value: reading.progress ?? 0).tint(gold)
                            } else if metric == .kinetics, let progress = reading.progress {
                                ProgressView(value: progress).tint(gold)
                            }
                            HStack(spacing: 3) {
                                if stale { Image(systemName: "clock") }
                                Text(reading.updatedAt, style: .relative)
                                Text("ago")
                            }.font(.caption2).foregroundStyle(.secondary)
                        } else {
                            Text("Open Ironroad").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }.lineLimit(1).minimumScaleFactor(0.65)
            default:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        if stale {
                            Image(systemName: "clock").font(.system(size: 10))
                        } else { icon.frame(width: 17, height: 17) }
                        Text(value).font(.system(.title3, design: .rounded, weight: .bold))
                            .lineLimit(1).minimumScaleFactor(0.5).widgetAccentable()
                        Text(metric.title).font(.system(size: 8, weight: .medium))
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }.padding(2)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .widgetURL(metric.url)
        .containerBackground(for: .widget) { Color.black }
    }

    private var icon: some View {
        let artwork = WatchComplicationArtwork.image(for: metric).map {
            Image(decorative: $0, scale: 2, orientation: .up)
        } ?? Image(systemName: metric.symbol)
        return artwork.resizable()
            .renderingMode(renderingMode == .fullColor ? .original : .template)
            .interpolation(.none).scaledToFit().foregroundStyle(gold).widgetAccentable()
    }
}
