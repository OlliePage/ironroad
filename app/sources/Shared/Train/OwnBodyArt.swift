import IronroadCore
import os
import SwiftUI

/// The drawings of a figure: the player's own body, or the stand-in.
struct FigureArt: Sendable {
    /// One for each step of a stride, or for each of the nine lights of a rest.
    let drawings: [UIImage]
    /// Art pixels that a body has round it and the stand-in has not.
    let margin: CGFloat

    func image(_ drawing: Int) -> Image {
        let frame = drawings[drawing]
        return Image(uiImage: frame).interpolation(frame.scale > 1 ? .high : .none)
    }

    var pixelBytes: Int {
        drawings.reduce(0) { total, frame in
            guard let image = frame.cgImage else { return total }
            return total + image.width * image.height * 4
        }
    }

    /// Where to draw it, for its feet to stand where the stand-in's do in `box`.
    func box(_ box: CGRect) -> CGRect {
        let across = (drawings.first?.size.width ?? 0) - 2 * margin
        guard margin > 0, across > 0 else { return box }
        let edge = margin * box.width / across
        return CGRect(x: box.minX - edge, y: box.minY - edge, width: box.width + 2 * edge, height: box.height + edge)
    }
}

/// The pictures of the player's own body, put together from the layers in
/// `design/assets/own-body`. When a picture has not been drawn, or has a file
/// missing or of the wrong size, the stand-in is shown: never half a body.
final class OwnBodyArt: Sendable {
    static let shipped = OwnBodyArt(folder: Bundle.main.url(forResource: "own-body", withExtension: nil),
                                    baseOnly: WardrobeSession.bundledResources != nil)

    private struct Key: Hashable {
        let name: String
        let body: OwnBody?
    }

    let book: BodyArtBook?
    private let folder: URL?
    private let baseOnly: Bool
    private let made = OSAllocatedUnfairLock<[Key: FigureArt]>(initialState: [:])

    init(folder: URL?, baseOnly: Bool = false) {
        self.folder = folder
        self.baseOnly = baseOnly
        book = folder.flatMap { try? Data(contentsOf: $0.appendingPathComponent("book.json")) }
            .flatMap { try? JSONDecoder().decode(BodyArtBook.self, from: $0) }
    }

    /// Before the first skills read, rest on the same stone with the lean, unequipped figure.
    func figure(_ name: String, of body: OwnBody?) -> FigureArt {
        let actor = (baseOnly ? body?.withoutClothing : body) ?? (name.hasPrefix("RestRoad") ? OwnBody(levels: [:]) : nil)
        let key = Key(name: name, body: book?.pictures[name] == nil ? nil : actor)
        if let known = made.withLock({ $0[key] }) { return known }
        let figure = figure(name, sheet: key.body.flatMap { sheet(name, of: $0) })
        made.withLock {
            // Two detailed rides fit alongside the small figures. Do not keep forty 8 MB riders.
            let budget = 20 * 1024 * 1024
            let cost = figure.pixelBytes
            guard cost <= budget else { return }
            if $0.count >= 40 || $0.values.reduce(cost, { $0 + $1.pixelBytes }) > budget { $0.removeAll() }
            $0[key] = figure
        }
        return figure
    }

    /// Accept only a complete, verified set in the book’s order.
    func figure(_ name: String, of body: OwnBody, layers: [Data]) -> FigureArt? {
        guard let files = book?.files(for: name, of: body), !files.isEmpty, files.count == layers.count,
              let own = sheet(name, count: files.count, layer: { UIImage(data: layers[$0])?.cgImage }) else { return nil }
        return figure(name, sheet: own)
    }

    private func figure(_ name: String, sheet own: CGImage?) -> FigureArt {
        let across = BodyArtBook.drawings[name] ?? 1, down = Self.lights(name)
        let sheet = own ?? JourneyArt.picture(name).cgImage
        let scale = CGFloat(own == nil ? 1 : (book?.pixelScale(for: name) ?? 1))
        let drawings = (0..<across * down).map { index in
            guard let sheet else { return UIImage() }
            let width = sheet.width / across, height = sheet.height / down
            let rect = CGRect(x: index % across * width, y: index / across * height, width: width, height: height)
            return sheet.cropping(to: rect).map { UIImage(cgImage: $0, scale: scale, orientation: .up) } ?? UIImage()
        }
        return FigureArt(drawings: drawings, margin: own == nil ? 0 : CGFloat(BodyArtBook.margin))
    }

    /// At rest the stand-in is painted nine times over, from night at the top to day.
    private static func lights(_ name: String) -> Int { name.hasPrefix("RestRoad") ? 9 : 1 }

    /// All its drawings in one. Of a body at rest only the day is drawn, and the other eight lights are made here.
    func sheet(_ name: String, of body: OwnBody) -> CGImage? {
        guard let folder, let files = book?.files(for: name, of: baseOnly ? body.withoutClothing : body) else { return nil }
        return sheet(name, count: files.count) {
            UIImage(contentsOfFile: folder.appendingPathComponent(files[$0]).path)?.cgImage
        }
    }

    private func sheet(_ name: String, count: Int, layer: (Int) -> CGImage?) -> CGImage? {
        guard let scale = book?.pixelScale(for: name),
              let standIn = UIImage(named: name)?.cgImage else { return nil }
        let lights = Self.lights(name), margin = BodyArtBook.margin
        let width = (standIn.width + 2 * margin * (BodyArtBook.drawings[name] ?? 1)) * scale
        let height = (standIn.height / lights + margin) * scale, row = width * 4
        guard let context = CGContext(
            data: nil, width: width, height: height * lights, bitsPerComponent: 8, bytesPerRow: row,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        context.interpolationQuality = .none
        for index in 0..<count {
            let drawn = autoreleasepool {
                guard let layer = layer(index),
                      layer.width == width, layer.height == height else { return false }
                // The day is the last of the nine, and Core Graphics counts up from the foot.
                context.draw(layer, in: CGRect(x: 0, y: 0, width: width, height: height))
                return true
            }
            guard drawn else { return nil }
        }
        let day = pixels + (lights - 1) * height * row
        for light in 0..<(lights - 1) {
            let share = Double(light) / Double(lights - 1), copy = pixels + light * height * row
            // Compute each tint once per possible channel value. The largest rest
            // drawing would otherwise need over nine million floating-point rounds.
            let tint = Self.night.map { base in
                let factor = base + (1 - base) * share
                return (0...255).map { UInt8((Double($0) * factor).rounded()) }
            }
            let red = tint[0], green = tint[1], blue = tint[2]
            for index in stride(from: 0, to: height * row, by: 4) {
                copy[index] = red[Int(day[index])]
                copy[index + 1] = green[Int(day[index + 1])]
                copy[index + 2] = blue[Int(day[index + 2])]
                copy[index + 3] = day[index + 3]
            }
        }
        return context.makeImage()
    }

    /// Of the day's red, green and blue, what is left at night. Measured on the stand-in, whose nine lights go up from it in even steps.
    static let night = [0.278, 0.336, 0.497]
}

extension EnvironmentValues {
    /// The player as they are today. Nil before the first read.
    @Entry var ownBody: OwnBody?
}
