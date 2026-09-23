import CoreText
import SwiftUI
import UIKit
import WidgetKit

/// WidgetKit archives the source bitmap, even when SwiftUI lays it out in a
/// tiny frame. Bound the actual pixels before passing artwork to the widget.
@MainActor
enum WatchComplicationArtwork {
    nonisolated static let maximumPixelSize = 56 // Largest icon: 28 points on a 2x Watch.
    private static let images: [WatchComplicationMetric: CGImage] = Dictionary(
        uniqueKeysWithValues: WatchComplicationMetric.allCases.compactMap { metric in
            bounded(asset: metric.asset).map { (metric, $0) }
        })

    private static let masks = images.compactMapValues(mask)

    static func image(for metric: WatchComplicationMetric, monochrome: Bool = false) -> CGImage? {
        monochrome ? masks[metric] : images[metric]
    }

    /// Skill art is bounded on demand rather than held for all sixteen tiles:
    /// timeline renders are rare and the extension's memory budget is small.
    static func image(asset: String, monochrome: Bool = false) -> CGImage? {
        guard let image = bounded(asset: asset) else { return nil }
        return monochrome ? mask(image) : image
    }

    nonisolated private static func bounded(asset: String) -> CGImage? {
        guard let source = UIImage(named: asset)?.cgImage,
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
        return context.makeImage()
    }

    nonisolated private static func mask(_ source: CGImage) -> CGImage? {
        let count = maximumPixelSize * maximumPixelSize * 4
        var pixels = [UInt8](repeating: 0, count: count)
        return pixels.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: maximumPixelSize, height: maximumPixelSize,
                bitsPerComponent: 8, bytesPerRow: maximumPixelSize * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
            else { return nil }
            context.draw(source, in: CGRect(x: 0, y: 0, width: maximumPixelSize, height: maximumPixelSize))
            let rgba = bytes.bindMemory(to: UInt8.self)
            for pixel in stride(from: 0, to: count, by: 4) {
                // watchOS preserves alpha when it replaces colour. Put the
                // sprite's lighting in alpha so its detail survives face tint.
                let luminance = 0.2126 * Double(rgba[pixel]) + 0.7152 * Double(rgba[pixel + 1])
                    + 0.0722 * Double(rgba[pixel + 2])
                let alpha = UInt8(min(255, 0.2 * Double(rgba[pixel + 3]) + 0.8 * luminance))
                for channel in 0..<4 { rgba[pixel + channel] = alpha }
            }
            return context.makeImage()
        }
    }
}

enum WatchComplicationStyle {
    static let gold = Color(red: 0.93, green: 0.72, blue: 0.34)
    /// Circular tokens stop growing here so the value stays proportionate.
    static let maximumTokenSide: CGFloat = 44
}

/// Bounded artwork, a luminance mask on tinted faces, or the symbol when the
/// art is missing.
struct WatchComplicationIcon: View {
    let symbol: String
    let artwork: @MainActor (_ monochrome: Bool) -> CGImage?
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let image = artwork(renderingMode != .fullColor).map {
            Image(decorative: $0, scale: 2, orientation: .up)
        } ?? Image(systemName: symbol)
        image.resizable()
            .renderingMode(renderingMode == .fullColor ? .original : .template)
            .interpolation(.none).scaledToFit().foregroundStyle(WatchComplicationStyle.gold).widgetAccentable()
    }
}

/// The square, size-capped design surface of a circular or corner slot.
struct WatchComplicationSlot<Content: View>: View {
    @ViewBuilder let content: (_ side: CGFloat) -> Content

    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height, WatchComplicationStyle.maximumTokenSide)
            content(side)
                .frame(width: side, height: side)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// A symbol over a large value: every circular token except the Kinetics coin.
struct WatchComplicationIconValue<Icon: View>: View {
    let side: CGFloat
    let value: String
    @ViewBuilder let icon: Icon

    var body: some View {
        VStack(spacing: -1) {
            icon.frame(width: side * 0.53, height: side * 0.53)
            Text(value).font(.system(size: side * 0.49, weight: .bold, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(.white).widgetAccentable()
        }
    }
}

struct WatchComplicationView: View {
    let metric: WatchComplicationMetric
    let reading: WatchComplicationReading?
    let date: Date
    let family: WidgetFamily
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.isLuminanceReduced) private var luminanceReduced
    private let gold = WatchComplicationStyle.gold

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
                Label {
                    HStack(spacing: 3) {
                        Text(value)
                        if stale { Image(systemName: "clock").font(.caption2) }
                    }
                } icon: {
                    Image(systemName: metric.symbol)
                }.foregroundStyle(.white).widgetAccentable()
            case .accessoryCorner:
                circular
            case .accessoryRectangular:
                HStack(spacing: 12) {
                    if metric == .kinetics {
                        coin.frame(width: 54, height: 54)
                    } else {
                        icon.frame(width: 32, height: 32)
                        Text(value).font(.system(size: 34, weight: .bold, design: .rounded))
                            .lineLimit(1).minimumScaleFactor(0.55).foregroundStyle(.white).widgetAccentable()
                    }
                    if let progress = reading?.progress, metric != .fitness {
                        ProgressView(value: progress).tint(gold).widgetAccentable()
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            default:
                circular
            }
        }
        .overlay(alignment: .topTrailing) {
            if stale && family != .accessoryInline {
                Image(systemName: "clock").font(.system(size: 8, weight: .bold)).padding(1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .widgetURL(metric.url)
        .containerBackground(for: .widget) { Color.black }
    }

    private var circular: some View {
        WatchComplicationSlot { side in
            if metric == .kinetics { coin }
            else { WatchComplicationIconValue(side: side, value: value) { icon } }
        }
    }

    private var coin: some View {
        WatchComplicationCoin(value: value, tinted: renderingMode != .fullColor || luminanceReduced,
                              dimmed: luminanceReduced).widgetAccentable()
    }

    private var icon: some View {
        WatchComplicationIcon(symbol: metric.symbol) { [metric] in
            WatchComplicationArtwork.image(for: metric, monochrome: $0)
        }
    }
}

/// Rasterise the complete token into a bounded image before WidgetKit applies
/// its colour groups. The tinted image carries the engraving in alpha, so a
/// replacement face colour preserves both the denomination and mint marks.
@MainActor
struct WatchComplicationCoin: View {
    let value: String
    let tinted: Bool
    let dimmed: Bool
    static let pixelSize = 88

    var body: some View {
        if let image = Self.image(value: value, tinted: tinted) {
            Image(decorative: image, scale: 2)
                .renderingMode(tinted ? .template : .original)
                .resizable().scaledToFit().opacity(dimmed ? 0.65 : 1)
        }
    }

    static func image(value: String, tinted: Bool) -> CGImage? {
        guard let context = CGContext(data: nil, width: pixelSize, height: pixelSize,
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
        else { return nil }
        context.scaleBy(x: CGFloat(pixelSize) / 100, y: CGFloat(pixelSize) / 100)
        func colour(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
            CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [r, g, b, a])!
        }
        func circle(_ inset: CGFloat) -> CGRect {
            CGRect(x: inset, y: inset, width: 100 - 2 * inset, height: 100 - 2 * inset)
        }
        func fill(_ inset: CGFloat, _ colour: CGColor) {
            context.setFillColor(colour); context.fillEllipse(in: circle(inset))
        }
        func stroke(_ inset: CGFloat, _ colour: CGColor, _ width: CGFloat) {
            context.setStrokeColor(colour); context.setLineWidth(width)
            context.strokeEllipse(in: circle(inset))
        }
        func gradient(_ inset: CGFloat, _ colours: [CGColor]) {
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colours as CFArray, locations: nil) else { return }
            context.saveGState()
            context.addEllipse(in: circle(inset)); context.clip()
            context.drawLinearGradient(gradient, start: CGPoint(x: 22, y: 90), end: CGPoint(x: 80, y: 0),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            context.restoreGState()
        }
        let dark = colour(0.25, 0.12, 0.025), bronze = colour(0.59, 0.33, 0.08)
        let gold = colour(0.94, 0.66, 0.19), light = colour(1, 0.91, 0.59)
        if tinted {
            // All detail is encoded in alpha; the denomination and rings
            // remain legible after any face tint replaces RGB.
            fill(3, colour(1, 1, 1, 0.045))
            stroke(3, colour(1, 1, 1, 0.95), 3)
            stroke(12, colour(1, 1, 1, 0.5), 1.4)
            stroke(16, colour(1, 1, 1, 0.18), 1)
        } else {
            gradient(1, [light, bronze, dark])
            gradient(4, [gold, dark, gold, light])
            fill(11, dark)
            gradient(14, [bronze, gold, light])
            stroke(16, colour(1, 0.91, 0.59, 0.55), 0.8)
        }
        for index in 0..<24 {
            let angle = Double(index) * .pi / 12
            context.move(to: CGPoint(x: 50 + cos(angle) * 41.5, y: 50 + sin(angle) * 41.5))
            context.addLine(to: CGPoint(x: 50 + cos(angle) * 45, y: 50 + sin(angle) * 45))
            context.setStrokeColor(tinted ? colour(1, 1, 1, index % 3 == 0 ? 0.9 : 0.45) : light)
            context.setLineWidth(1.35); context.setLineCap(.round); context.strokePath()
        }
        let fontSize = max(20, min(49, 82 / max(1.7, Double(value.count) * 0.68)))
        let font = CTFontCreateWithName("Georgia-Bold" as CFString, fontSize, nil)
        func denomination(_ colour: CGColor, _ offset: CGPoint) {
            let string = NSAttributedString(string: value, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): colour
            ])
            let line = CTLineCreateWithAttributedString(string)
            let bounds = CTLineGetBoundsWithOptions(line, [.useGlyphPathBounds])
            context.textPosition = CGPoint(x: 50 - bounds.midX + offset.x, y: 49 - bounds.midY + offset.y)
            CTLineDraw(line, context)
        }
        if tinted {
            denomination(colour(1, 1, 1), .zero)
        } else {
            denomination(dark, CGPoint(x: 0.9, y: -1.5))
            denomination(light, CGPoint(x: -0.3, y: 0.8))
            denomination(colour(1, 0.87, 0.47), .zero)
        }
        return context.makeImage()
    }
}
