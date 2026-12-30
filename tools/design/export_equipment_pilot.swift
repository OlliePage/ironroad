import Foundation
import CoreGraphics
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

// Reproducible raster packaging of the pilot masters and selected field guide cells.
// Preserve the masters; fit their visible bounds inside a shared safe area.
struct Manifest: Decodable {
    struct Export: Decodable {
        let base_points: Int
        let scales: [Int]
        let visible_content_fraction: Double
        let bounds_alpha_threshold: UInt8
    }
    struct Asset: Decodable {
        let asset_id: String
        let source: String
        let source_sha256: String
        let asset_name: String
        let cell: Int?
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

func illustration(_ asset: Manifest.Asset, in folder: URL, fieldGuide: Bool) throws -> CGImage {
    let file = folder.appendingPathComponent(asset.source)
    let data = try Data(contentsOf: file)
    try require(digest(data) == asset.source_sha256, "Source changed: \(asset.source)")
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        throw ExportError.invalid("Cannot decode \(asset.source)")
    }
    if !fieldGuide {
        try require(asset.cell == nil && asset.source == "images/" + asset.asset_id + ".png",
                    "Unexpected pilot source path")
        try require(image.width == 1254 && image.height == 1254, "Unexpected master dimensions")
        return image
    }
    // Each position is zero-based and reads from left to right, top row first.
    // Cross-check against the original prompt before extracting a single item.
    let prompt = file.deletingPathExtension().appendingPathExtension("prompt.txt")
    let order = try String(contentsOf: prompt, encoding: .utf8).split(separator: "\n")
        .first { $0.hasPrefix("cells: ") }?.split(separator: " ").dropFirst()
    guard asset.source == file.lastPathComponent, image.width == 1536, image.height == 1024,
          let cell = asset.cell, (0..<6).contains(cell), let order, order.count == 6,
          Array(order)[cell] == asset.asset_id,
          let item = image.cropping(to: CGRect(x: cell % 3 * 512, y: cell / 3 * 512, width: 512, height: 512)) else {
        throw ExportError.invalid("Check sheet or cell for \(asset.asset_id)")
    }
    return item
}

func run() throws {
    let args = Array(CommandLine.arguments.dropFirst())
    try require(args.allSatisfy { ["--field-guide", "--check"].contains($0) },
                "Usage: swift tools/design/export_equipment_pilot.swift [--field-guide] [--check]")
    let checkOnly = args.contains("--check")
    let fieldGuide = args.contains("--field-guide")
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let pack = fieldGuide ? "candidates/field-guide-v1" : "approved/equipment-pilot-v2"
    let sourceRoot = root.appendingPathComponent("design/items/" + pack)
    let manifest = try JSONDecoder().decode(Manifest.self,
        from: Data(contentsOf: sourceRoot.appendingPathComponent("manifest.json")))
    let settings = manifest.runtime_export
    try require(settings.base_points == (fieldGuide ? 160 : 256) && settings.scales == [1, 2, 3]
                && settings.visible_content_fraction == 0.76 && settings.bounds_alpha_threshold == 8,
                "Unexpected export settings; review the asset contract before changing them")
    try require(manifest.assets.count == (fieldGuide ? 47 : 6)
                && Set(manifest.assets.map(\.asset_name)).count == manifest.assets.count,
                "Unexpected asset count or duplicate name in \(pack)")
    let catalog = root.appendingPathComponent("app/sources/Shared/SkillAssets.xcassets/Items")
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

    if !fieldGuide {
        try write(json(["info": info]), to: catalog.appendingPathComponent("Contents.json"))
    }
    for asset in manifest.assets {
        // AD-034 points the manifest at a different live pendant. This master
        // still owns only the AD-033 original, never the compact imageset.
        let name = "Item_" + asset.asset_id
        let pendantAlias = !fieldGuide && name == "Item_road_amulet" && asset.asset_name == name + "_compact"
        try require((asset.asset_name == name || pendantAlias) && !name.contains("/"),
                    "Asset name must match its stable id")
        let image = try illustration(asset, in: sourceRoot, fieldGuide: fieldGuide)
        let visible = try bounds(image, threshold: settings.bounds_alpha_threshold)
        if fieldGuide {
            try require(visible.minX > 0 && visible.minY > 0 && visible.maxX < 512 && visible.maxY < 512,
                        "Check sheet gutters for \(asset.asset_id)")
        }
        var entries: [[String: Any]] = []
        for scale in settings.scales {
            let edge = settings.base_points * scale
            let ratio = CGFloat(edge) * settings.visible_content_fraction / max(visible.width, visible.height)
            try require(ratio <= 1, "Need a larger source for \(asset.asset_id)")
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
            let file = name + (scale == 1 ? "" : "@\(scale)x") + ".png"
            let encoded = try png(result)
            try write(encoded, to: catalog.appendingPathComponent(name + ".imageset/" + file))
            entries.append(["idiom": "universal", "scale": "\(scale)x", "filename": file])
            receipt.append(["asset_id": asset.asset_id, "file": file, "scale": scale, "width": edge, "height": edge,
                            "bytes": encoded.count, "sha256": digest(encoded),
                            "visible_bounds": [Int(renderedBounds.minX), Int(renderedBounds.minY), Int(renderedBounds.width), Int(renderedBounds.height)]])
        }
        try write(json(["info": info, "images": entries]),
                  to: catalog.appendingPathComponent(name + ".imageset/Contents.json"))
    }
    try write(json(["schema_version": 1, "exports": receipt]),
              to: sourceRoot.appendingPathComponent("runtime-exports.json"))
    print("\(pack) · \(receipt.count) transparent sRGB exports \(checkOnly ? "match" : "written")")
}

do { try run() } catch { fputs("\(error)\n", stderr); exit(1) }
