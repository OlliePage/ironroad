import CoreGraphics

/// Sample a painted figure in its own pixel coordinates (origin at top left).
/// A pose supplies points on a sparse grid. Interpolate between them before
/// resampling premultiplied colours, so small gains survive at wrist size.
enum PhysiqueRaster {
    static func warp(_ image: CGImage, regions: [CGRect]? = nil, step: Int = 1,
                     sample: (Double, Double) -> (Double, Double)) -> CGImage? {
        let width = image.width, height = image.height
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        guard step > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let canvas = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                    bytesPerRow: width * 4, space: space,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = canvas.data else { return nil }
        canvas.draw(image, in: bounds)
        typealias Pixel = SIMD4<UInt8>
        let pixels = data.bindMemory(to: Pixel.self, capacity: width * height)
        func colour(_ x: Int, _ y: Int) -> SIMD4<Float> {
            guard x >= 0, x < width, y >= 0, y < height else { return .zero }
            return SIMD4<Float>(pixels[y * width + x])
        }
        func bilinear(_ x: Double, _ y: Double) -> Pixel {
            let a = Int(x.rounded(.down)), b = Int(y.rounded(.down))
            let u = Float(x - Double(a)), v = Float(y - Double(b))
            let top = colour(a, b) * (1 - u) + colour(a + 1, b) * u
            let bottom = colour(a, b + 1) * (1 - u) + colour(a + 1, b + 1) * u
            let rgba: SIMD4<Float> = top + (bottom - top) * v
            return Pixel(UInt8(rgba.x.rounded()), UInt8(rgba.y.rounded()),
                         UInt8(rgba.z.rounded()), UInt8(rgba.w.rounded()))
        }
        for region in regions ?? [bounds] {
            let rect = region.integral.intersection(bounds)
            guard !rect.isEmpty else { continue }
            let left = Int(rect.minX), right = Int(rect.maxX)
            let top = Int(rect.minY), bottom = Int(rect.maxY)
            // Each region belongs to a different frame. Stage just the
            // changed rectangle instead of duplicating the entire strip.
            let span = right - left
            let fitted = UnsafeMutablePointer<Pixel>.allocate(capacity: span * (bottom - top))
            defer { fitted.deallocate() }
            for j in top..<bottom {
                (fitted + (j - top) * span).initialize(from: pixels + j * width + left, count: span)
            }
            // Store offsets, so cells outside the trained muscle can be skipped.
            func row(_ y: Int) -> [SIMD2<Double>] {
                stride(from: left, to: right + step, by: step).map { column in
                    let px = Double(min(column, right - 1)), py = Double(min(y, bottom - 1))
                    let (x, y) = sample(px, py)
                    return SIMD2(x - px, y - py)
                }
            }
            var upper = row(top)
            for y in stride(from: top, to: bottom, by: step) {
                let lower = row(y + step)
                let dy = Double(max(1, min(bottom - 1 - y, step)))
                for (i, x) in stride(from: left, to: right, by: step).enumerated() {
                    let a = upper[i], b = upper[i + 1], c = lower[i], d = lower[i + 1]
                    if a == .zero && b == .zero && c == .zero && d == .zero { continue }
                    let dx = Double(max(1, min(right - 1 - x, step)))
                    for j in y..<min(y + step, bottom) {
                        let t = Double(j - y) / dy
                        let start = a + (c - a) * t
                        let delta = (b + (d - b) * t - start) / dx
                        var offset = start
                        for k in x..<min(x + step, right) {
                            fitted[(j - top) * span + k - left] = bilinear(Double(k) + offset.x, Double(j) + offset.y)
                            offset += delta
                        }
                    }
                }
                upper = lower
            }
            for j in top..<bottom {
                (pixels + j * width + left).update(from: fitted + (j - top) * span, count: span)
            }
        }
        return canvas.makeImage()
    }
}
