#!/usr/bin/env swift

import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

private let canvasSize = 256
private let contentSize = 224
private let backgroundTolerance = 20

private struct Crop: Codable {
    let x: Int
    let y: Int
    let width: Int
    let height: Int
}

private struct AssetDefinition {
    let skill: String
    let assetName: String
    let sourceName: String
    let crop: Crop
}

// Skills whose artwork is a finished, owner-approved export rather than a crop of
// the 1 September screenshots. The extractor copies these files byte for byte and
// never re-crops a screenshot for them.
private struct PreservedAsset {
    let skill: String
    let assetName: String
    let sourcePath: String
    let selectionPath: String
}

private let preservedAssets: [String: PreservedAsset] = [
    "flexibility": .init(
        skill: "flexibility",
        assetName: "SkillFlexibility",
        sourcePath: "design/concepts/skill-flexibility/SkillFlexibility.png",
        selectionPath: "design/concepts/skill-flexibility/selection.json"
    ),
]

// Coordinates use a top-left origin and deliberately stop before the supplied
// labels and tile trim. The foreground itself is found deterministically below.
private let definitions: [AssetDefinition] = [
    .init(skill: "chest", assetName: "SkillChest", sourceName: "Screenshot 2026-09-01 at 22.40.13.png", crop: .init(x: 45, y: 32, width: 230, height: 250)),
    .init(skill: "back", assetName: "SkillBack", sourceName: "Screenshot 2026-09-01 at 22.41.12.png", crop: .init(x: 32, y: 48, width: 254, height: 205)),
    .init(skill: "shoulders", assetName: "SkillShoulders", sourceName: "Screenshot 2026-09-01 at 22.42.02.png", crop: .init(x: 85, y: 35, width: 188, height: 240)),
    .init(skill: "biceps", assetName: "SkillBiceps", sourceName: "Screenshot 2026-09-01 at 22.41.18.png", crop: .init(x: 52, y: 33, width: 210, height: 214)),
    .init(skill: "triceps", assetName: "SkillTriceps", sourceName: "Screenshot 2026-09-01 at 22.41.22.png", crop: .init(x: 45, y: 35, width: 190, height: 212)),
    .init(skill: "forearms", assetName: "SkillForearms", sourceName: "Screenshot 2026-09-01 at 22.42.12.png", crop: .init(x: 60, y: 24, width: 225, height: 225)),
    .init(skill: "quads", assetName: "SkillQuads", sourceName: "Screenshot 2026-09-01 at 22.41.27.png", crop: .init(x: 70, y: 25, width: 173, height: 218)),
    .init(skill: "hamstrings", assetName: "SkillHamstrings", sourceName: "Screenshot 2026-09-01 at 22.42.06.png", crop: .init(x: 40, y: 20, width: 200, height: 218)),
    .init(skill: "glutes", assetName: "SkillGlutes", sourceName: "Screenshot 2026-09-01 at 22.41.31.png", crop: .init(x: 70, y: 30, width: 183, height: 220)),
    .init(skill: "calves", assetName: "SkillCalves", sourceName: "Screenshot 2026-09-01 at 22.41.35.png", crop: .init(x: 110, y: 25, width: 125, height: 221)),
    .init(skill: "core", assetName: "SkillCore", sourceName: "Screenshot 2026-09-01 at 22.41.42.png", crop: .init(x: 46, y: 40, width: 194, height: 210)),
    .init(skill: "endurance", assetName: "SkillEndurance", sourceName: "Screenshot 2026-09-01 at 22.40.25.png", crop: .init(x: 40, y: 10, width: 280, height: 260)),
    .init(skill: "conditioning", assetName: "SkillConditioning", sourceName: "Screenshot 2026-09-01 at 22.41.05.png", crop: .init(x: 33, y: 31, width: 201, height: 190)),
    .init(skill: "flexibility", assetName: "SkillFlexibility", sourceName: "Screenshot 2026-09-01 at 22.41.50.png", crop: .init(x: 26, y: 29, width: 210, height: 214)),
    .init(skill: "prayer", assetName: "SkillPrayer", sourceName: "Screenshot 2026-09-01 at 22.41.54.png", crop: .init(x: 48, y: 34, width: 214, height: 212)),
]

private struct PixelImage {
    let width: Int
    let height: Int
    var pixels: [UInt8]

    func offset(x: Int, y: Int) -> Int {
        (y * width + x) * 4
    }
}

private struct Bounds: Codable {
    let x: Int
    let y: Int
    let width: Int
    let height: Int
}

private struct ManifestEntry: Codable {
    let skill: String
    let assetName: String
    let source: String
    let sourceSHA256: String
    let crop: Crop?
    let provenance: String?
    let extractedBounds: Bounds
    let output: String
    let outputSHA256: String
}

private struct Manifest: Codable {
    let schemaVersion: Int
    let generator: String
    let colourSpace: String
    let canvasPixels: Int
    let contentBoxPixels: Int
    let backgroundTolerance: Int
    let assets: [ManifestEntry]
}

private enum ExtractionError: Error, CustomStringConvertible {
    case cannotLoad(URL)
    case cannotCreateContext
    case cropOutOfBounds(URL, Crop)
    case noForeground(URL)
    case cannotWrite(URL)
    case preservedAssetInvalid(URL)

    var description: String {
        switch self {
        case let .cannotLoad(url):
            "Could not decode PNG at \(url.path)"
        case .cannotCreateContext:
            "Could not create an sRGB bitmap context"
        case let .cropOutOfBounds(url, crop):
            "Crop \(crop) falls outside \(url.lastPathComponent)"
        case let .noForeground(url):
            "No foreground survived extraction for \(url.lastPathComponent)"
        case let .cannotWrite(url):
            "Could not write PNG at \(url.path)"
        case let .preservedAssetInvalid(url):
            "Preserved asset \(url.path) is not a \(canvasSize) x \(canvasSize) PNG with visible pixels"
        }
    }
}

private func loadPNG(at url: URL) throws -> PixelImage {
    guard
        let source = CGImageSourceCreateWithURL(url as CFURL, nil),
        let image = CGImageSourceCreateImageAtIndex(source, 0, [
            kCGImageSourceShouldCache: true,
            kCGImageSourceShouldAllowFloat: false,
        ] as CFDictionary)
    else {
        throw ExtractionError.cannotLoad(url)
    }

    let width = image.width
    let height = image.height
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    guard let colourSpace = CGColorSpace(name: CGColorSpace.sRGB) else {
        throw ExtractionError.cannotCreateContext
    }

    let created = pixels.withUnsafeMutableBytes { bytes -> Bool in
        guard let context = CGContext(
            data: bytes.baseAddress,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colourSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ) else {
            return false
        }

        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return true
    }

    guard created else { throw ExtractionError.cannotCreateContext }
    return PixelImage(width: width, height: height, pixels: pixels)
}

private func crop(_ source: PixelImage, to rect: Crop, sourceURL: URL) throws -> PixelImage {
    guard
        rect.x >= 0,
        rect.y >= 0,
        rect.width > 0,
        rect.height > 0,
        rect.x + rect.width <= source.width,
        rect.y + rect.height <= source.height
    else {
        throw ExtractionError.cropOutOfBounds(sourceURL, rect)
    }

    var result = PixelImage(
        width: rect.width,
        height: rect.height,
        pixels: [UInt8](repeating: 0, count: rect.width * rect.height * 4)
    )
    for y in 0 ..< rect.height {
        let sourceStart = source.offset(x: rect.x, y: rect.y + y)
        let targetStart = result.offset(x: 0, y: y)
        let count = rect.width * 4
        result.pixels.replaceSubrange(
            targetStart ..< targetStart + count,
            with: source.pixels[sourceStart ..< sourceStart + count]
        )
    }
    return result
}

private func median(_ values: [UInt8]) -> Int {
    let sorted = values.sorted()
    return Int(sorted[sorted.count / 2])
}

private func perimeterColour(of image: PixelImage) -> (red: Int, green: Int, blue: Int) {
    let thickness = min(4, min(image.width, image.height) / 2)
    var reds: [UInt8] = []
    var greens: [UInt8] = []
    var blues: [UInt8] = []

    for y in 0 ..< image.height {
        for x in 0 ..< image.width where x < thickness || y < thickness || x >= image.width - thickness || y >= image.height - thickness {
            let offset = image.offset(x: x, y: y)
            guard image.pixels[offset + 3] > 0 else { continue }
            reds.append(image.pixels[offset])
            greens.append(image.pixels[offset + 1])
            blues.append(image.pixels[offset + 2])
        }
    }

    return (median(reds), median(greens), median(blues))
}

private func foregroundMask(for image: PixelImage) -> [Bool] {
    let background = perimeterColour(of: image)
    let pixelCount = image.width * image.height
    var backgroundConnected = [Bool](repeating: false, count: pixelCount)
    var queue: [Int] = []
    queue.reserveCapacity(pixelCount)

    func isBackgroundLike(_ index: Int) -> Bool {
        let offset = index * 4
        if image.pixels[offset + 3] == 0 { return true }
        let redDelta = abs(Int(image.pixels[offset]) - background.red)
        let greenDelta = abs(Int(image.pixels[offset + 1]) - background.green)
        let blueDelta = abs(Int(image.pixels[offset + 2]) - background.blue)
        return max(redDelta, max(greenDelta, blueDelta)) <= backgroundTolerance
    }

    func enqueue(_ index: Int) {
        guard !backgroundConnected[index], isBackgroundLike(index) else { return }
        backgroundConnected[index] = true
        queue.append(index)
    }

    for x in 0 ..< image.width {
        enqueue(x)
        enqueue((image.height - 1) * image.width + x)
    }
    for y in 0 ..< image.height {
        enqueue(y * image.width)
        enqueue(y * image.width + image.width - 1)
    }

    var cursor = 0
    while cursor < queue.count {
        let index = queue[cursor]
        cursor += 1
        let x = index % image.width
        let y = index / image.width
        if x > 0 { enqueue(index - 1) }
        if x + 1 < image.width { enqueue(index + 1) }
        if y > 0 { enqueue(index - image.width) }
        if y + 1 < image.height { enqueue(index + image.width) }
    }

    let candidate = backgroundConnected.map(!)
    var retained = [Bool](repeating: false, count: pixelCount)
    var componentVisited = [Bool](repeating: false, count: pixelCount)
    let minimumArea = max(20, pixelCount / 2_000)
    if ProcessInfo.processInfo.environment["SKILL_LOGO_DEBUG"] == "1" {
        print("debug: background=\(background) candidate=\(candidate.filter { $0 }.count) minimumArea=\(minimumArea)")
    }

    for start in 0 ..< pixelCount where candidate[start] && !componentVisited[start] {
        var component: [Int] = []
        var componentQueue = [start]
        componentVisited[start] = true
        var componentCursor = 0
        var touchesTop = false
        var touchesBottom = false
        var touchesLeft = false
        var touchesRight = false
        var componentMinimumX = image.width
        var componentMinimumY = image.height
        var componentMaximumX = 0
        var componentMaximumY = 0

        while componentCursor < componentQueue.count {
            let index = componentQueue[componentCursor]
            componentCursor += 1
            component.append(index)
            let x = index % image.width
            let y = index / image.width
            componentMinimumX = min(componentMinimumX, x)
            componentMinimumY = min(componentMinimumY, y)
            componentMaximumX = max(componentMaximumX, x)
            componentMaximumY = max(componentMaximumY, y)
            touchesTop = touchesTop || y == 0
            touchesBottom = touchesBottom || y == image.height - 1
            touchesLeft = touchesLeft || x == 0
            touchesRight = touchesRight || x == image.width - 1

            for dy in -1 ... 1 {
                for dx in -1 ... 1 where dx != 0 || dy != 0 {
                    let neighbourX = x + dx
                    let neighbourY = y + dy
                    guard
                        neighbourX >= 0,
                        neighbourY >= 0,
                        neighbourX < image.width,
                        neighbourY < image.height
                    else { continue }
                    let neighbour = neighbourY * image.width + neighbourX
                    guard candidate[neighbour], !componentVisited[neighbour] else { continue }
                    componentVisited[neighbour] = true
                    componentQueue.append(neighbour)
                }
            }
        }

        if ProcessInfo.processInfo.environment["SKILL_LOGO_DEBUG"] == "1", component.count >= minimumArea {
            print("debug: component=\(component.count) bounds=(\(componentMinimumX),\(componentMinimumY))-(\(componentMaximumX),\(componentMaximumY)) edges=(top:\(touchesTop), bottom:\(touchesBottom), left:\(touchesLeft), right:\(touchesRight))")
        }
        // A few supplied anatomical drawings intentionally continue through the
        // top of their source crop. Side/bottom contact instead signals tile or
        // label residue and is rejected.
        guard component.count >= minimumArea, !touchesBottom, !touchesLeft, !touchesRight else { continue }
        for index in component { retained[index] = true }
    }

    return retained
}

private func bounds(of mask: [Bool], width: Int, height: Int, sourceURL: URL) throws -> Bounds {
    var minimumX = width
    var minimumY = height
    var maximumX = -1
    var maximumY = -1
    for index in mask.indices where mask[index] {
        let x = index % width
        let y = index / width
        minimumX = min(minimumX, x)
        minimumY = min(minimumY, y)
        maximumX = max(maximumX, x)
        maximumY = max(maximumY, y)
    }
    guard maximumX >= minimumX, maximumY >= minimumY else {
        throw ExtractionError.noForeground(sourceURL)
    }
    return Bounds(
        x: minimumX,
        y: minimumY,
        width: maximumX - minimumX + 1,
        height: maximumY - minimumY + 1
    )
}

private func normalise(_ source: PixelImage, mask: [Bool], bounds: Bounds) -> PixelImage {
    var output = PixelImage(
        width: canvasSize,
        height: canvasSize,
        pixels: [UInt8](repeating: 0, count: canvasSize * canvasSize * 4)
    )
    let scale = min(
        Double(contentSize) / Double(bounds.width),
        Double(contentSize) / Double(bounds.height)
    )
    let targetWidth = max(1, Int((Double(bounds.width) * scale).rounded()))
    let targetHeight = max(1, Int((Double(bounds.height) * scale).rounded()))
    let originX = (canvasSize - targetWidth) / 2
    let originY = (canvasSize - targetHeight) / 2

    for targetY in 0 ..< targetHeight {
        let sourceY = bounds.y + min(bounds.height - 1, targetY * bounds.height / targetHeight)
        for targetX in 0 ..< targetWidth {
            let sourceX = bounds.x + min(bounds.width - 1, targetX * bounds.width / targetWidth)
            let sourceIndex = sourceY * source.width + sourceX
            guard mask[sourceIndex] else { continue }
            let sourceOffset = source.offset(x: sourceX, y: sourceY)
            let targetOffset = output.offset(x: originX + targetX, y: originY + targetY)
            output.pixels[targetOffset] = source.pixels[sourceOffset]
            output.pixels[targetOffset + 1] = source.pixels[sourceOffset + 1]
            output.pixels[targetOffset + 2] = source.pixels[sourceOffset + 2]
            output.pixels[targetOffset + 3] = source.pixels[sourceOffset + 3]
        }
    }
    return output
}

private func makeCGImage(_ image: PixelImage) throws -> CGImage {
    guard
        let colourSpace = CGColorSpace(name: CGColorSpace.sRGB),
        let provider = CGDataProvider(data: Data(image.pixels) as CFData),
        let result = CGImage(
            width: image.width,
            height: image.height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: image.width * 4,
            space: colourSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    else {
        throw ExtractionError.cannotCreateContext
    }
    return result
}

private func writePNG(_ image: PixelImage, to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw ExtractionError.cannotWrite(url)
    }
    CGImageDestinationAddImage(destination, try makeCGImage(image), [
        kCGImageDestinationLossyCompressionQuality: 1,
    ] as CFDictionary)
    guard CGImageDestinationFinalize(destination) else {
        throw ExtractionError.cannotWrite(url)
    }
}

private func alphaBounds(of image: PixelImage, sourceURL: URL) throws -> Bounds {
    var minX = image.width, minY = image.height, maxX = -1, maxY = -1
    for y in 0 ..< image.height {
        for x in 0 ..< image.width where image.pixels[image.offset(x: x, y: y) + 3] > 0 {
            minX = min(minX, x); maxX = max(maxX, x)
            minY = min(minY, y); maxY = max(maxY, y)
        }
    }
    guard maxX >= 0 else { throw ExtractionError.preservedAssetInvalid(sourceURL) }
    return Bounds(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
}

private func sha256(of url: URL) throws -> String {
    let digest = SHA256.hash(data: try Data(contentsOf: url))
    return digest.map { String(format: "%02x", $0) }.joined()
}

private func writeJSON<T: Encodable>(_ value: T, to url: URL) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    var data = try encoder.encode(value)
    data.append(0x0A)
    try data.write(to: url, options: .atomic)
}

private struct AssetContents: Encodable {
    struct Image: Encodable {
        let filename: String
        let idiom = "universal"
        let scale = "1x"
    }

    struct Info: Encodable {
        let author = "xcode"
        let version = 1
    }

    let images: [Image]
    let info = Info()
}

private struct CatalogueContents: Encodable {
    struct Info: Encodable {
        let author = "xcode"
        let version = 1
    }

    let info = Info()
}

private func contactSheet(from images: [PixelImage]) -> PixelImage {
    let columns = 5
    let rows = (images.count + columns - 1) / columns
    var sheet = PixelImage(
        width: columns * canvasSize,
        height: rows * canvasSize,
        pixels: [UInt8](repeating: 0, count: columns * canvasSize * rows * canvasSize * 4)
    )
    for index in 0 ..< sheet.width * sheet.height {
        let offset = index * 4
        let x = index % sheet.width
        let y = index / sheet.width
        let shade: UInt8 = ((x / 16 + y / 16).isMultiple(of: 2)) ? 48 : 58
        sheet.pixels[offset] = shade
        sheet.pixels[offset + 1] = shade
        sheet.pixels[offset + 2] = shade
        sheet.pixels[offset + 3] = 255
    }

    for (index, image) in images.enumerated() {
        let row = index / columns
        let column = index % columns
        for y in 0 ..< canvasSize {
            for x in 0 ..< canvasSize {
                let sourceOffset = image.offset(x: x, y: y)
                let alphaOffset = image.offset(x: x, y: y) + 3
                guard image.pixels[alphaOffset] > 0 else { continue }
                let targetOffset = sheet.offset(x: column * canvasSize + x, y: row * canvasSize + y)
                sheet.pixels[targetOffset] = image.pixels[sourceOffset]
                sheet.pixels[targetOffset + 1] = image.pixels[sourceOffset + 1]
                sheet.pixels[targetOffset + 2] = image.pixels[sourceOffset + 2]
            }
        }
    }
    return sheet
}

private func main() throws {
    let scriptURL = URL(fileURLWithPath: #filePath).standardizedFileURL
    let repository = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
    let sourceDirectory = repository.appending(path: "design/SKILL LOGOS", directoryHint: .isDirectory)
    let catalogue = repository.appending(path: "app/sources/Shared/SkillIcons.xcassets", directoryHint: .isDirectory)
    let manifestURL = repository.appending(path: "app/sources/Shared/SkillAssets.manifest.json")
    // The contact sheet is review output, so it goes where the caller says (argument or
    // environment variable), never to a hard-coded temporary directory.
    let contactSheetPath = CommandLine.arguments.dropFirst().first
        ?? ProcessInfo.processInfo.environment["IRONROAD_SKILL_LOGOS_CONTACT_SHEET"]
    let contactSheetURL = contactSheetPath.map { URL(fileURLWithPath: $0) }
    let repositoryPath = repository.path(percentEncoded: false)
    let repositoryPrefix = repositoryPath.hasSuffix("/") ? repositoryPath : repositoryPath + "/"

    func repositoryRelativePath(_ url: URL) -> String {
        let path = url.path(percentEncoded: false)
        guard path.hasPrefix(repositoryPrefix) else { return path }
        return String(path.dropFirst(repositoryPrefix.count))
    }

    try FileManager.default.createDirectory(at: catalogue, withIntermediateDirectories: true)
    try writeJSON(CatalogueContents(), to: catalogue.appending(path: "Contents.json"))

    var manifestEntries: [ManifestEntry] = []
    var normalisedImages: [PixelImage] = []

    for definition in definitions {
        if let preserved = preservedAssets[definition.skill] {
            let sourceURL = repository.appending(path: preserved.sourcePath)
            let image = try loadPNG(at: sourceURL)
            guard image.width == canvasSize, image.height == canvasSize else {
                throw ExtractionError.preservedAssetInvalid(sourceURL)
            }
            let preservedBounds = try alphaBounds(of: image, sourceURL: sourceURL)
            normalisedImages.append(image)

            let imageSet = catalogue.appending(path: "\(preserved.assetName).imageset", directoryHint: .isDirectory)
            let outputURL = imageSet.appending(path: "\(preserved.assetName).png")
            try FileManager.default.createDirectory(at: imageSet, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: outputURL)
            try FileManager.default.copyItem(at: sourceURL, to: outputURL)
            try writeJSON(
                AssetContents(images: [.init(filename: outputURL.lastPathComponent)]),
                to: imageSet.appending(path: "Contents.json")
            )
            manifestEntries.append(.init(
                skill: preserved.skill,
                assetName: preserved.assetName,
                source: repositoryRelativePath(sourceURL),
                sourceSHA256: try sha256(of: sourceURL),
                crop: nil,
                provenance: "Owner-selected generated artwork, copied byte for byte; see \(preserved.selectionPath)",
                extractedBounds: preservedBounds,
                output: repositoryRelativePath(outputURL),
                outputSHA256: try sha256(of: outputURL)
            ))
            print("\(preserved.skill): preserved \(sourceURL.lastPathComponent) -> \(outputURL.lastPathComponent)")
            continue
        }

        let sourceURL = sourceDirectory.appending(path: definition.sourceName)
        let source = try loadPNG(at: sourceURL)
        let cropped = try crop(source, to: definition.crop, sourceURL: sourceURL)
        let mask = foregroundMask(for: cropped)
        let extractedBounds = try bounds(of: mask, width: cropped.width, height: cropped.height, sourceURL: sourceURL)
        let normalised = normalise(cropped, mask: mask, bounds: extractedBounds)
        normalisedImages.append(normalised)

        let imageSet = catalogue.appending(path: "\(definition.assetName).imageset", directoryHint: .isDirectory)
        let outputURL = imageSet.appending(path: "\(definition.assetName).png")
        try writePNG(normalised, to: outputURL)
        try writeJSON(
            AssetContents(images: [.init(filename: outputURL.lastPathComponent)]),
            to: imageSet.appending(path: "Contents.json")
        )

        manifestEntries.append(.init(
            skill: definition.skill,
            assetName: definition.assetName,
            source: repositoryRelativePath(sourceURL),
            sourceSHA256: try sha256(of: sourceURL),
            crop: definition.crop,
            provenance: nil,
            extractedBounds: extractedBounds,
            output: repositoryRelativePath(outputURL),
            outputSHA256: try sha256(of: outputURL)
        ))
        print("\(definition.skill): \(extractedBounds.width)x\(extractedBounds.height) -> \(outputURL.lastPathComponent)")
    }

    try writeJSON(
        Manifest(
            schemaVersion: 1,
            generator: "tools/scripts/extract-skill-logos.swift",
            colourSpace: "sRGB IEC61966-2.1",
            canvasPixels: canvasSize,
            contentBoxPixels: contentSize,
            backgroundTolerance: backgroundTolerance,
            assets: manifestEntries
        ),
        to: manifestURL
    )
    print("manifest: \(manifestURL.path)")
    if let contactSheetURL {
        try writePNG(contactSheet(from: normalisedImages), to: contactSheetURL)
        print("contact sheet: \(contactSheetURL.path)")
    } else {
        print("contact sheet: skipped (pass an output path or set IRONROAD_SKILL_LOGOS_CONTACT_SHEET)")
    }
}

do {
    try main()
} catch {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8))
    exit(1)
}
