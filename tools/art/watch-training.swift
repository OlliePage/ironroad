// Compile the drawings the wrist can show, in its own pixel sizes. The
// Watch looks up these PNGs with the same names as the phone's catalogues.
// Run on the build host without network access or changes to sources.
// Only --stage-wardrobe also runs the Python wardrobe exporter.
import Foundation
import ImageIO
import CoreGraphics
import UniformTypeIdentifiers

enum Problem: Error { case badDrawing(String), badBook, tooLarge(Int), usage }
let arguments = CommandLine.arguments
guard arguments.count == 3
        || (arguments.count == 4 && ["--body-only", "--portraits-only"].contains(arguments[3]))
        || (arguments.count == 5 && arguments[3] == "--stage-wardrobe")
else { throw Problem.usage }
let bodyOnly = arguments.last == "--body-only"
let wardrobe = arguments.count == 5 ? URL(fileURLWithPath: arguments[4], isDirectory: true) : nil
let files = FileManager.default
let root = URL(fileURLWithPath: arguments[1], isDirectory: true)
let destination = URL(fileURLWithPath: arguments[2], isDirectory: true)
let shared = root.appendingPathComponent("app/sources/Shared")
let source = root.appendingPathComponent("design/assets/own-body")
let bodyRoot = wardrobe.map { $0.deletingLastPathComponent().appendingPathComponent("watch-compiler") } ?? destination
let body = bodyRoot.appendingPathComponent("own-body")
var bytes = 0

func emit(_ data: Data, to url: URL) throws {
    try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    bytes += data.count
    if (try? Data(contentsOf: url)) != data { try data.write(to: url, options: .atomic) }
}

func compile(_ input: URL, to output: URL, divisor: Int = 1, maximum: Int? = nil) throws {
    try autoreleasepool {
        guard let source = CGImageSourceCreateWithURL(input as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width % divisor == 0, image.height % divisor == 0 else { throw Problem.badDrawing(input.path) }
        let longest = max(image.width, image.height)
        let ratio = maximum.map { min(1, Double($0) / Double(longest)) } ?? (1 / Double(divisor))
        if ratio == 1 { try emit(Data(contentsOf: input), to: output); return }
        let width = Int((Double(image.width) * ratio).rounded())
        let height = Int((Double(image.height) * ratio).rounded())
        let data = NSMutableData()
        guard let canvas = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let file = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { throw Problem.badDrawing(input.path) }
        canvas.interpolationQuality = .high
        canvas.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let result = canvas.makeImage() else { throw Problem.badDrawing(input.path) }
        CGImageDestinationAddImage(file, result, nil)
        guard CGImageDestinationFinalize(file) else { throw Problem.badDrawing(input.path) }
        try emit(data as Data, to: output)
    }
}

func compilePortraits() throws {
    // The 170 pt Equipment view needs at most 340 px of a 1,610-unit pose.
    // Each source has its own crop and scale. Size it by the painted rectangle
    // while keeping the phone's registration, finger order and suit selections.
    let portraits = root.appendingPathComponent("design/assets/PortraitGear")
    let output = destination.appendingPathComponent("PortraitGear")
    var lengths: [String: Int] = [:]
    func measure(_ node: Any) throws {
        if let entries = node as? [String: Any] {
            if let name = entries["file"] as? String {
                guard !name.hasPrefix("/"), !name.split(separator: "/").contains(".."),
                      let width = entries["width"] as? Int, let height = entries["height"] as? Int,
                      width > 0, height > 0 else { throw Problem.badBook }
                lengths[name] = max(lengths[name, default: 0], width, height)
            } else {
                for value in entries.values { try measure(value) }
            }
        } else if let array = node as? [Any] {
            for value in array { try measure(value) }
        }
    }
    // Only the widget is player-only. On Watch Rook can visit or race.
    func wearerOnly(_ node: Any) -> Any {
        if let entries = node as? [String: Any] {
            return entries.filter { $0.key != "rival" }.mapValues(wearerOnly)
        }
        if let array = node as? [Any] { return array.map(wearerOnly) }
        return node
    }
    for path in ["index.json", "armour/index.json", "armour/extras.json"] {
        let data = try Data(contentsOf: portraits.appendingPathComponent(path))
        let original = try JSONSerialization.jsonObject(with: data)
        let book = arguments.last == "--portraits-only" ? wearerOnly(original) : original
        try measure(book)
        try emit(JSONSerialization.data(withJSONObject: book, options: [.sortedKeys]),
                 to: output.appendingPathComponent(path))
    }
    guard !lengths.isEmpty else { throw Problem.badBook }
    for (name, length) in lengths {
        let path = name + ".png"
        try compile(portraits.appendingPathComponent(path), to: output.appendingPathComponent(path),
                    maximum: name.hasPrefix("pose/front-") ? 488 : (length * 340 + 1609) / 1610)
    }
}

if arguments.last == "--portraits-only" {
    try compilePortraits()
    guard bytes < 12 * 1024 * 1024 else { throw Problem.tooLarge(bytes) }
    exit(EXIT_SUCCESS)
}

// The phone also draws a standing traveller and a landscape valley at rest.
// The Watch uses just the seated portrait. Keep all the movement frames and
// stage/slot choices, with integral frame boundaries at two physical pixels.
let raw = try Data(contentsOf: source.appendingPathComponent("book.json"))
guard var book = try JSONSerialization.jsonObject(with: raw) as? [String: Any],
      var poses = book["pictures"] as? [String: Any],
      var scales = book["scales"] as? [String: Int] else { throw Problem.badBook }
for pose in poses.keys.sorted() {
    if pose.hasPrefix("RestRoad") && pose != "RestRoadTallSitting" {
        poses.removeValue(forKey: pose)
        scales.removeValue(forKey: pose)
        continue
    }
    guard let scale = scales[pose], scale > 0 else { throw Problem.badBook }
    let divisor = scale.isMultiple(of: 2) ? scale / 2 : 1
    scales[pose] = scale / divisor
    let originals = try files.contentsOfDirectory(at: source.appendingPathComponent(pose), includingPropertiesForKeys: nil)
    for layer in originals where layer.pathExtension == "png" {
        try compile(layer, to: body.appendingPathComponent(pose).appendingPathComponent(layer.lastPathComponent), divisor: divisor)
    }
}
book["pictures"] = poses
book["scales"] = scales
try emit(JSONSerialization.data(withJSONObject: book, options: .sortedKeys), to: body.appendingPathComponent("book.json"))
if let wardrobe {
    // Use the very same compiled bytes for the installed body and the object store.
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    let python = ProcessInfo.processInfo.environment["IRONROAD_WARDROBE_PYTHON"] ?? "python3"
    process.arguments = [python, root.appendingPathComponent("tools/art/wardrobe_bundle.py").path,
                         wardrobe.path, "--watch", "--source", body.path]
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { exit(process.terminationStatus) }
    let installed = wardrobe.appendingPathComponent("local")
    bytes = try files.subpathsOfDirectory(atPath: installed.path).reduce(0) { count, path in
        let values = try installed.appendingPathComponent(path).resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        return count + (values.isRegularFile == true ? (values.fileSize ?? 0) : 0)
    }
}
print("Watch body and kit: \(bytes) bytes")
if bodyOnly { exit(EXIT_SUCCESS) }

// Keep frame strips and their scale intact. Downsize only illustrations,
// including the smaller inventory art and the portion of the valley on Watch.
let bounds = ["RestSeated": 320, "RestFitted": 320, "RestRoadTallValley": 900,
              "TrainRunFar": 1072, "TrainRunGround": 536, "TrainRowRiver": 536, "TrainRunStone": 256,
              "WorldMapRegion01": 900]
var seen = Set<String>()
for catalogue in ["TrainRoad", "TrainRunAssets", "KineticsAssets", "SkillAssets"] {
    let directory = shared.appendingPathComponent(catalogue + ".xcassets")
    guard let contents = files.enumerator(at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
    else { throw Problem.badDrawing(directory.path) }
    for case let folder as URL in contents where folder.pathExtension == "imageset" {
        let name = folder.deletingPathExtension().lastPathComponent
        let images = try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        let candidates = [name + "@2x.png", name + ".png", name + "@1x.png"]
        guard let file = candidates.compactMap({ candidate in images.first { $0.lastPathComponent == candidate } }).first,
              seen.insert(name).inserted else { throw Problem.badDrawing(folder.path) }
        let isIcon = catalogue == "SkillAssets" || catalogue == "KineticsAssets"
        try compile(file, to: destination.appendingPathComponent(name + ".png"), maximum: bounds[name] ?? (isIcon ? 184 : nil))
    }
}
try compilePortraits()
print("Watch: \(seen.count) drawings plus \(poses.count) poses, \(bytes) bytes in total")
guard bytes < 24 * 1024 * 1024 else { throw Problem.tooLarge(bytes) }
