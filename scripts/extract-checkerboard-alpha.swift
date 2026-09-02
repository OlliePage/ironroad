#!/usr/bin/env swift

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count == 3 else {
    FileHandle.standardError.write(
        Data("usage: extract-checkerboard-alpha.swift INPUT OUTPUT\n".utf8)
    )
    exit(64)
}

let inputURL = URL(fileURLWithPath: CommandLine.arguments[1])
let outputURL = URL(fileURLWithPath: CommandLine.arguments[2])
guard let source = CGImageSourceCreateWithURL(inputURL as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
    FileHandle.standardError.write(Data("could not decode input image\n".utf8))
    exit(65)
}

let width = image.width
let height = image.height
let bytesPerPixel = 4
let bytesPerRow = width * bytesPerPixel
var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
let colourSpace = CGColorSpaceCreateDeviceRGB()
let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)

let drewImage = pixels.withUnsafeMutableBytes { bytes -> Bool in
    guard let baseAddress = bytes.baseAddress,
          let context = CGContext(
              data: baseAddress,
              width: width,
              height: height,
              bitsPerComponent: 8,
              bytesPerRow: bytesPerRow,
              space: colourSpace,
              bitmapInfo: bitmapInfo.rawValue
          ) else { return false }
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    return true
}
guard drewImage else {
    FileHandle.standardError.write(Data("could not create bitmap context\n".utf8))
    exit(70)
}

// The generated extraction uses two near-white neutral checker colours. The
// main field reaches the canvas boundary, while the leather loop encloses one
// large island of the same field. Remove edge-connected candidates and large
// enclosed candidate components; small neutral metal highlights remain intact.
func isBackgroundCandidate(_ pixelIndex: Int) -> Bool {
    let offset = pixelIndex * bytesPerPixel
    let red = Int(pixels[offset])
    let green = Int(pixels[offset + 1])
    let blue = Int(pixels[offset + 2])
    let minimum = min(red, green, blue)
    let maximum = max(red, green, blue)
    return minimum >= 210 && maximum - minimum <= 10
}

var background = [UInt8](repeating: 0, count: width * height)
var queue: [Int] = []
queue.reserveCapacity(width * height)

func enqueue(_ index: Int) {
    guard background[index] == 0, isBackgroundCandidate(index) else { return }
    background[index] = 1
    queue.append(index)
}

for x in 0..<width {
    enqueue(x)
    enqueue((height - 1) * width + x)
}
for y in 0..<height {
    enqueue(y * width)
    enqueue(y * width + width - 1)
}

var cursor = 0
while cursor < queue.count {
    let index = queue[cursor]
    cursor += 1
    let x = index % width
    let y = index / width
    if x > 0 { enqueue(index - 1) }
    if x + 1 < width { enqueue(index + 1) }
    if y > 0 { enqueue(index - width) }
    if y + 1 < height { enqueue(index + width) }
}

let minimumEnclosedBackgroundPixels = 4_096
for seed in background.indices
where background[seed] == 0 && isBackgroundCandidate(seed) {
    var component = [seed]
    var componentMaximumX = seed % width
    background[seed] = 2
    var componentCursor = 0
    while componentCursor < component.count {
        let index = component[componentCursor]
        componentCursor += 1
        let x = index % width
        let y = index / width
        let neighbours = [
            x > 0 ? index - 1 : -1,
            x + 1 < width ? index + 1 : -1,
            y > 0 ? index - width : -1,
            y + 1 < height ? index + width : -1
        ]
        for neighbour in neighbours
        where neighbour >= 0
            && background[neighbour] == 0
            && isBackgroundCandidate(neighbour) {
            background[neighbour] = 2
            component.append(neighbour)
            componentMaximumX = max(componentMaximumX, neighbour % width)
        }
    }
    // The only enclosed checker field is inside the left-hand leather loop.
    // Constraining the component spatially prevents broad metal highlights on
    // the plates and bar from ever being classified as background.
    if component.count >= minimumEnclosedBackgroundPixels,
       componentMaximumX < width / 3 {
        for index in component { background[index] = 1 }
    }
}

for index in background.indices where background[index] == 1 {
    let offset = index * bytesPerPixel
    pixels[offset] = 0
    pixels[offset + 1] = 0
    pixels[offset + 2] = 0
    pixels[offset + 3] = 0
}

let outputImage: CGImage? = pixels.withUnsafeMutableBytes { bytes in
    guard let baseAddress = bytes.baseAddress,
          let context = CGContext(
              data: baseAddress,
              width: width,
              height: height,
              bitsPerComponent: 8,
              bytesPerRow: bytesPerRow,
              space: colourSpace,
              bitmapInfo: bitmapInfo.rawValue
          ) else { return nil }
    return context.makeImage()
}
guard let outputImage,
      let destination = CGImageDestinationCreateWithURL(
          outputURL as CFURL,
          UTType.png.identifier as CFString,
          1,
          nil
      ) else {
    FileHandle.standardError.write(Data("could not create output image\n".utf8))
    exit(70)
}

CGImageDestinationAddImage(destination, outputImage, nil)
guard CGImageDestinationFinalize(destination) else {
    FileHandle.standardError.write(Data("could not write output image\n".utf8))
    exit(74)
}
