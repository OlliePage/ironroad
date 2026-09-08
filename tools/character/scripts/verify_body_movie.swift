// Decode every video frame, then extract stills from the actual encoded movie.
// Swift + system frameworks only; no ffmpeg/Homebrew dependency.
import AVFoundation
import AppKit
import Foundation

guard CommandLine.arguments.count == 3 else { fatalError("movie.mp4 output-directory required") }
let url = URL(fileURLWithPath: CommandLine.arguments[1])
let output = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
let asset = AVURLAsset(url: url)
guard let track = asset.tracks(withMediaType: .video).first else { fatalError("No video track") }
let reader = try AVAssetReader(asset: asset)
let frames = AVAssetReaderTrackOutput(track: track, outputSettings: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
])
frames.alwaysCopiesSampleData = false
reader.add(frames)
guard reader.startReading() else { fatalError("Cannot decode video") }
var count = 0
var lastTime = -Double.infinity
while let sample = frames.copyNextSampleBuffer() {
    guard CMSampleBufferGetImageBuffer(sample) != nil else { fatalError("Undecodable frame") }
    let time = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sample))
    guard time > lastTime else { fatalError("Non-monotonic video samples") }
    lastTime = time
    count += 1
}
guard reader.status == .completed else { fatalError("Incomplete video: \(String(describing: reader.error))") }
let generator = AVAssetImageGenerator(asset: asset)
generator.appliesPreferredTrackTransform = true
generator.requestedTimeToleranceBefore = .zero
generator.requestedTimeToleranceAfter = .zero
for (name, frame) in [("poster", 0), ("walk", 240), ("growth", 629)] {
    let cg = try generator.copyCGImage(at: CMTime(value: Int64(frame), timescale: 30), actualTime: nil)
    let bitmap = NSBitmapImageRep(cgImage: cg)
    guard let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("PNG failed") }
    try png.write(to: output.appendingPathComponent("\(name).png"), options: .atomic)
}
let result: [String: Any] = [
    "frames": count, "duration_seconds": CMTimeGetSeconds(asset.duration),
    "fps": Double(track.nominalFrameRate), "width": Int(track.naturalSize.width),
    "height": Int(track.naturalSize.height), "decoded_all_frames": true,
    "last_presentation_seconds": lastTime
]
let json = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
print(String(decoding: json, as: UTF8.self))
