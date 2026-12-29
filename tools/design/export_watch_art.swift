import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// Deterministic catalogue export of approved source illustrations. Creative edits
// are made with imagegen and preserved separately; source images stay unchanged.
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let catalog = root.appendingPathComponent("app/sources/watchOS/WatchArt.xcassets")
try FileManager.default.createDirectory(at: catalog, withIntermediateDirectories: true)
let info: [String: Any] = ["info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: info, options: [.prettyPrinted, .sortedKeys])
    .write(to: catalog.appendingPathComponent("Contents.json"))
let inputs: [(String, String, CGFloat, CGRect?)] = [
    ("WatchCharacterIronbound", "2026-09-09-paper-doll-mace.png", 180, nil),
    ("WatchCharacterUnarmed", "2026-09-09-paper-doll-unarmed.png", 180, nil),
    ("WatchHitPoints", "2026-09-09-hit-points-heart.png", 40,
     CGRect(x: 0.22, y: 0.22, width: 0.56, height: 0.56))
]
for (name, file, height, crop) in inputs {
    let sourceURL = root.appendingPathComponent("design/concepts/watch/art/" + file)
    guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
          var image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { fatalError(file) }
    if let crop {
        let rect = CGRect(x: crop.minX * CGFloat(image.width), y: crop.minY * CGFloat(image.height),
                          width: crop.width * CGFloat(image.width), height: crop.height * CGFloat(image.height))
        guard let cropped = image.cropping(to: rect.integral) else { fatalError("crop") }
        image = cropped
    }
    let folder = catalog.appendingPathComponent(name + ".imageset")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var images: [[String: Any]] = []
    for scale in 1...3 {
        let h = Int(height) * scale
        let w = Int((CGFloat(h) * CGFloat(image.width) / CGFloat(image.height)).rounded())
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
              bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { fatalError("context") }
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let filename = name + (scale == 1 ? "" : "@\(scale)x") + ".png"
        guard let output = CGImageDestinationCreateWithURL(folder.appendingPathComponent(filename) as CFURL,
              UTType.png.identifier as CFString, 1, nil), let result = context.makeImage() else { fatalError("export") }
        CGImageDestinationAddImage(output, result, nil)
        guard CGImageDestinationFinalize(output) else { fatalError("write") }
        images.append(["idiom": "universal", "scale": "\(scale)x", "filename": filename])
        print("\(name): \(w) × \(h) @\(scale)x")
    }
    var contents = info
    contents["images"] = images
    try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
        .write(to: folder.appendingPathComponent("Contents.json"))
}
