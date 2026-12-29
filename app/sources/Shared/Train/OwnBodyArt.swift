import IronroadCore
import os
import SwiftUI

/// The drawings of a figure: the player's own body, or the stand-in.
struct FigureArt: Sendable {
    /// One for each step of a stride, or for each of the nine lights of a rest.
    let drawings: [UIImage]
    /// Art pixels that a body has round it and the stand-in has not.
    let margin: CGFloat

    func image(_ drawing: Int) -> Image { Image(uiImage: drawings[drawing]).interpolation(.none) }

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
    static let shipped = OwnBodyArt(folder: Bundle.main.url(forResource: "own-body", withExtension: nil))

    private struct Key: Hashable {
        let name: String
        let body: OwnBody?
    }

    let book: BodyArtBook?
    private let folder: URL?
    private let made = OSAllocatedUnfairLock<[Key: FigureArt]>(initialState: [:])

    init(folder: URL?) {
        self.folder = folder
        book = folder.flatMap { try? Data(contentsOf: $0.appendingPathComponent("book.json")) }
            .flatMap { try? JSONDecoder().decode(BodyArtBook.self, from: $0) }
    }

    /// `name` is one of `BodyArtBook.drawings`. Nobody's body, before the first read, is the stand-in.
    func figure(_ name: String, of body: OwnBody?) -> FigureArt {
        let isDrawn = body != nil && book?.pictures[name] != nil, key = Key(name: name, body: isDrawn ? body : nil)
        if let known = made.withLock({ $0[key] }) { return known }
        let across = BodyArtBook.drawings[name] ?? 1, down = Self.lights(name)
        let own = body.flatMap { sheet(name, of: $0) }, sheet = own ?? JourneyArt.picture(name).cgImage
        let drawings = (0..<across * down).map { index in
            guard let sheet else { return UIImage() }
            let width = sheet.width / across, height = sheet.height / down
            return sheet.cropping(to: CGRect(x: index % across * width, y: index / across * height, width: width, height: height)).map { UIImage(cgImage: $0) } ?? UIImage()
        }
        let figure = FigureArt(drawings: drawings, margin: own == nil ? 0 : CGFloat(BodyArtBook.margin))
        made.withLock {
            // Another body, or a player who has tried on everything they own.
            if $0.count >= 40 { $0.removeAll() }
            $0[key] = figure
        }
        return figure
    }

    /// At rest the stand-in is painted nine times over, from night at the top to day.
    private static func lights(_ name: String) -> Int { name.hasPrefix("RestRoad") ? 9 : 1 }

    /// All its drawings in one. Of a body at rest only the day is drawn, and the other eight lights are made here.
    func sheet(_ name: String, of body: OwnBody) -> CGImage? {
        guard let folder, let files = book?.files(for: name, of: body), let standIn = UIImage(named: name)?.cgImage else { return nil }
        let lights = Self.lights(name), margin = BodyArtBook.margin
        let width = standIn.width + 2 * margin * (BodyArtBook.drawings[name] ?? 1), height = standIn.height / lights + margin, row = width * 4
        guard let context = CGContext(
            data: nil, width: width, height: height * lights, bitsPerComponent: 8, bytesPerRow: row,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        context.interpolationQuality = .none
        for file in files {
            guard let layer = UIImage(contentsOfFile: folder.appendingPathComponent(file).path)?.cgImage,
                  layer.width == width, layer.height == height else { return nil }
            // The day is the last of the nine, and Core Graphics counts up from the foot.
            context.draw(layer, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        let day = pixels + (lights - 1) * height * row
        for light in 0..<(lights - 1) {
            let share = Double(light) / Double(lights - 1), copy = pixels + light * height * row
            let tint = Self.night.map { $0 + (1 - $0) * share }
            for index in 0..<(height * row) {
                copy[index] = index % 4 == 3 ? day[index] : UInt8((Double(day[index]) * tint[index % 4]).rounded())
            }
        }
        return context.makeImage()
    }

    /// Of the day's red, green and blue, what is left at night. Measured on the stand-in, whose nine lights go up from it in even steps.
    static let night = [0.278, 0.336, 0.497]
}

extension EnvironmentValues {
    /// The player as they are today. Nil before the first read, and the stand-in is shown.
    @Entry var ownBody: OwnBody?
}
