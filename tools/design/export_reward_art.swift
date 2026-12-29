import Foundation
import CoreGraphics
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

// Reproducible raster packaging of approved artwork, not creative image editing.
// Preserve the masters; fit their visible bounds inside a shared safe area.
struct Manifest: Decodable {
    struct Export: Decodable {
        let base_points: Int
        let scales: [Int]
        let visible_content_fraction: Double
        let bounds_alpha_threshold: UInt8
        /// Repo-relative folder for the image sets; absent means the shipped catalogue.
        let destination: String?
    }
    struct Asset: Decodable {
        let asset_id: String
        let source: String
        let source_sha256: String
        let asset_name: String
    }
    let runtime_export: Export
    let assets: [Asset]
}

enum ExportError: Error, CustomStringConvertible {
    case invalid(String)
    var description: String {
        switch self { case .invalid(let message): message }
    }
}

func require(_ condition: Bool, _ message: String) throws {
    if !condition { throw ExportError.invalid(message) }
}

func digest(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

let colourSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

func context(width: Int, height: Int) throws -> CGContext {
    guard let result = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: width * 4, space: colourSpace, bitmapInfo: bitmapInfo) else {
        throw ExportError.invalid("Cannot create RGBA export context")
    }
    return result
}

func bounds(_ image: CGImage, threshold: UInt8) throws -> CGRect {
    let canvas = try context(width: image.width, height: image.height)
    canvas.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let bytes = canvas.data!.assumingMemoryBound(to: UInt8.self)
    var x0 = image.width, y0 = image.height, x1 = -1, y1 = -1
    for y in 0..<image.height {
        for x in 0..<image.width where bytes[(y * image.width + x) * 4 + 3] >= threshold {
            x0 = min(x0, x); x1 = max(x1, x)
            y0 = min(y0, y); y1 = max(y1, y)
        }
    }
    try require(x1 >= x0 && y1 >= y0, "Image contains no visible artwork")
    // Pixel rows in the image buffer run top to bottom; drawing uses a bottom-left origin.
    return CGRect(x: x0, y: image.height - 1 - y1, width: x1 - x0 + 1, height: y1 - y0 + 1)
}

func png(_ image: CGImage) throws -> Data {
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
        throw ExportError.invalid("Cannot create PNG destination")
    }
    CGImageDestinationAddImage(destination, image, nil)
    try require(CGImageDestinationFinalize(destination), "Cannot encode PNG")
    return data as Data
}

func run() throws {
    let args = Array(CommandLine.arguments.dropFirst())
    let usage = "Usage: swift tools/design/export_reward_art.swift reward-fragments-v1|reward-potions-v1|armoury-runtime-v1 [--check]"
    try require((1...2).contains(args.count) && (args.count == 1 || args[1] == "--check"), usage)
    let store = args[0]
    try require(["reward-fragments-v1", "reward-potions-v1", "armoury-runtime-v1"].contains(store), usage)
    let checkOnly = args.count == 2
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let sourceRoot = root.appendingPathComponent("design/items/approved/" + store)
    let manifest = try JSONDecoder().decode(Manifest.self,
        from: Data(contentsOf: sourceRoot.appendingPathComponent("manifest.json")))
    let settings = manifest.runtime_export
    try require(settings.base_points == 256 && settings.scales == [1, 2, 3]
                && settings.visible_content_fraction == 0.76 && settings.bounds_alpha_threshold == 8,
                "Unexpected export settings; review the asset contract before changing them")
    try require(!manifest.assets.isEmpty
                && Set(manifest.assets.map(\.asset_name)).count == manifest.assets.count,
                "The approved set must contain distinct assets")
    let shippedCatalog = "app/sources/Shared/SkillAssets.xcassets/Items"
    let catalog = root.appendingPathComponent(settings.destination ?? shippedCatalog)
    let approvedRoot = root.appendingPathComponent("design/items/approved").standardizedFileURL.path + "/"
    let fm = FileManager.default
    let info: [String: Any] = ["author": "xcode", "version": 1]
    var receipt: [[String: Any]] = []

    func write(_ data: Data, to url: URL) throws {
        if checkOnly {
            try require(fm.fileExists(atPath: url.path), "Missing derived asset: \(url.path)")
            try require(try Data(contentsOf: url) == data, "Stale derived asset: \(url.path)")
        } else {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        }
    }

    func json(_ value: Any) throws -> Data {
        var data = try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        data.append(10)
        return data
    }

    if settings.destination == nil {
        try write(json(["info": info]), to: catalog.appendingPathComponent("Contents.json"))
    }
    for asset in manifest.assets {
        try require(asset.asset_name == "Item_" + asset.asset_id,
                    "Asset name must match its stable id")
        // A runtime store may point at masters kept in a sibling approved pack, never outside them.
        let sourceURL = sourceRoot.appendingPathComponent(asset.source).standardizedFileURL
        try require(asset.source.hasSuffix("images/" + asset.asset_id + ".png")
                    && sourceURL.path.hasPrefix(approvedRoot), "Unexpected source path")
        let data = try Data(contentsOf: sourceURL)
        try require(digest(data) == asset.source_sha256, "Approved master changed: \(asset.asset_id)")
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ExportError.invalid("Cannot decode \(asset.source)")
        }
        try require(image.width == 1254 && image.height == 1254, "Unexpected master dimensions")
        let visible = try bounds(image, threshold: settings.bounds_alpha_threshold)
        var entries: [[String: Any]] = []
        for scale in settings.scales {
            let edge = settings.base_points * scale
            let ratio = CGFloat(edge) * settings.visible_content_fraction / max(visible.width, visible.height)
            let draw = CGRect(x: (CGFloat(edge) - visible.width * ratio) / 2 - visible.minX * ratio,
                              y: (CGFloat(edge) - visible.height * ratio) / 2 - visible.minY * ratio,
                              width: CGFloat(image.width) * ratio, height: CGFloat(image.height) * ratio)
            let canvas = try context(width: edge, height: edge)
            canvas.interpolationQuality = .high
            canvas.draw(image, in: draw)
            guard let result = canvas.makeImage() else { throw ExportError.invalid("Cannot finish \(asset.asset_id)") }
            let renderedBounds = try bounds(result, threshold: settings.bounds_alpha_threshold)
            let inset = CGFloat(edge) * 0.12
            try require(renderedBounds.minX >= inset - 2 && renderedBounds.minY >= inset - 2
                        && renderedBounds.maxX <= CGFloat(edge) - inset + 2
                        && renderedBounds.maxY <= CGFloat(edge) - inset + 2,
                        "Export safe area failed: \(asset.asset_id) @\(scale)x")
            let file = asset.asset_name + (scale == 1 ? "" : "@\(scale)x") + ".png"
            let encoded = try png(result)
            try write(encoded, to: catalog.appendingPathComponent(asset.asset_name + ".imageset/" + file))
            entries.append(["idiom": "universal", "scale": "\(scale)x", "filename": file])
            receipt.append(["asset_id": asset.asset_id, "file": file, "scale": scale, "width": edge, "height": edge,
                            "bytes": encoded.count, "sha256": digest(encoded),
                            "visible_bounds": [Int(renderedBounds.minX), Int(renderedBounds.minY), Int(renderedBounds.width), Int(renderedBounds.height)]])
        }
        try write(json(["info": info, "images": entries]),
                  to: catalog.appendingPathComponent(asset.asset_name + ".imageset/Contents.json"))
    }
    try write(json(["schema_version": 1, "exports": receipt]),
              to: sourceRoot.appendingPathComponent("runtime-exports.json"))
    print("\(store): \(manifest.assets.count) approved masters verified; \(receipt.count) transparent sRGB exports \(checkOnly ? "match" : "written"), with 12% visible safe area.")
}

do { try run() } catch { fputs("\(error)\n", stderr); exit(1) }
