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

    /// A first outing, a rival and an account change all need complete art
    /// before there are any skills to read. Keep the stand-in for a missing sheet.
    func figure(_ name: String, of body: OwnBody?) -> FigureArt {
        let actor = (baseOnly ? body?.withoutClothing : body) ?? OwnBody(levels: [:])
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
              let own = sheet(name, body: body, files: files, layer: { UIImage(data: layers[$0])?.cgImage }) else { return nil }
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
        return sheet(name, body: body, files: files) {
            UIImage(contentsOfFile: folder.appendingPathComponent(files[$0]).path)?.cgImage
        }
    }

    private func sheet(_ name: String, body: OwnBody, files: [String], layer: (Int) -> CGImage?) -> CGImage? {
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
        for index in files.indices {
            let drawn = autoreleasepool {
                guard let layer = layer(index),
                      layer.width == width, layer.height == height else { return false }
                let fitted = MotionFit.fit(layer, pose: name, file: files[index], body: body, scale: scale)
                // The day is the last of the nine, and Core Graphics counts up from the foot.
                context.draw(fitted, in: CGRect(x: 0, y: 0, width: width, height: height))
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

/// The rig paints a few complete sizes of each moving part. Fit the difference
/// between the size we actually received and each muscle's current growth.
/// Work on one layer at a time, before occlusion and the nine lights. This keeps
/// kit on its own armature and leaves the road, bicycle, oars and grips alone.
private enum MotionFit {
    typealias Point = SIMD2<Double>

    /// A muscle widens across its bone. Fall off smoothly along the bone, so
    /// the joints don't move and a flexed forearm can cross the torso freely.
    struct Muscle {
        let centre, axis, normal: Point
        let extent, radius, front, back: Double

        var box: CGRect {
            let x = abs(axis.x) * extent + abs(normal.x) * radius
            let y = abs(axis.y) * extent + abs(normal.y) * radius
            return CGRect(x: centre.x - x, y: centre.y - y, width: 2 * x, height: 2 * y)
        }

        func displacement(_ point: Point) -> Point {
            let offset = point - centre
            let along = (offset.x * axis.x + offset.y * axis.y) / extent
            guard abs(along) < 1 else { return .zero }
            let across = offset.x * normal.x + offset.y * normal.y
            // Leave enough room for the largest contraction (a small biceps
            // on the largest arm) without folding the sampled edge back.
            let edge = min(1, max(0, 1.5 * (1 - abs(across) / radius)))
            let gain = across > 0 ? front : back
            return normal * (across * gain * edge * (1 - along * along) * (1 - along * along))
        }
    }

    static func fit(_ image: CGImage, pose: String, file: String, body: OwnBody, scale: Int) -> CGImage {
        guard let count = BodyArtBook.drawings[pose], image.width.isMultiple(of: count) else { return image }
        // The book writes <layer>[-<item>]-<stage>.png. Only the registered
        // muscle and garment layers below have a fitting. Never resize props.
        let stem = file.dropFirst(pose.count + 1).dropLast(4)
        let far = stem.hasPrefix("far-")
        let parts = stem.split(separator: "-")
        let index = far || stem.hasPrefix("near-") ? 1 : 0
        guard parts.indices.contains(index) else { return image }
        let region = parts[index]
        let painted: Double
        if let suffix = parts.last, let stage = Int(suffix), (1...OwnBody.stages).contains(stage) {
            painted = Double(stage - 1) / Double(OwnBody.stages - 1)
        } else if region == "linen" || region == "belt" {
            // The upright and rowing rigs each have one wrap for every build.
            painted = 0.5
        } else {
            return image
        }
        let width = image.width / count
        var frames = [[Muscle]](), boxes = [CGRect]()
        for frame in 0..<count {
            let rig = Skeleton(pose, frame: frame, count: count, far: far, whole: region == "whole")
            let muscles = rig.muscles(region, body: body, painted: painted, scale: Double(scale) / 6)
            guard !muscles.isEmpty else { return image }
            let box = muscles.reduce(CGRect.null) { $0.union($1.box) }.integral
            let bounded = box.intersection(CGRect(x: 0, y: 0, width: width, height: image.height))
            guard !bounded.isNull else { return image }
            boxes.append(bounded.offsetBy(dx: CGFloat(width * frame), dy: 0))
            frames.append(muscles)
        }
        return PhysiqueRaster.warp(image, regions: boxes, step: max(1, scale / 2)) { x, y in
            let frame = min(Int(x) / width, count - 1)
            let point = Point(x - Double(frame * width), y)
            var shift = Point.zero
            for part in frames[frame] { shift += part.displacement(point) }
            return (x - shift.x, y - shift.y)
        } ?? image
    }

    struct Skeleton {
        let shoulder, elbow, hand, hip, knee, ankle: Point
        let facing: Double
        let ride: Bool

        func muscles(_ region: Substring, body: OwnBody, painted: Double, scale: Double) -> [Muscle] {
            var result = [Muscle]()
            func muscle(_ from: Point, _ to: Point, at: Double, span: Double, radius: Double,
                        gain: Double, front: Skill, back: Skill? = nil) {
                let a = body.growth(front) - painted, b = body.growth(back ?? front) - painted
                guard a != 0 || b != 0 else { return }
                let bone = to - from, length = hypot(bone.x, bone.y)
                let axis = bone / length
                // A flexor and its opposite share a small amount of fullness,
                // but only training the relevant side reveals its full profile.
                func thickness(_ delta: Double) -> Double {
                    gain * delta / (1 + gain * (painted + delta))
                }
                result.append(Muscle(centre: (from + at * bone) * scale, axis: axis,
                                     normal: Point(axis.y, -axis.x) * facing, extent: span * length * scale,
                                     radius: radius * length * scale, front: thickness(0.8 * a + 0.2 * b),
                                     back: thickness(0.8 * b + 0.2 * a)))
            }
            let whole = region == "whole"
            // The two cuts of an upright jerkin or trousers differ in breadth
            // by 17–19%. Bare muscles and cycling breeches have a wider range.
            // Using the skin's gain for cloth would shrink it on the next cut.
            let trousers = region == "breeches" && !ride
            let greaves = region == "bootleg" || (ride && region == "shin")
            if whole || region == "arm" {
                muscle(shoulder, elbow, at: 0.03, span: 0.52, radius: 0.73, gain: 0.43, front: .shoulders)
                muscle(shoulder, elbow, at: 0.56, span: 0.51, radius: 0.65, gain: 0.58, front: .biceps, back: .triceps)
                muscle(elbow, hand, at: 0.38, span: 0.47, radius: 0.51, gain: 0.45, front: .forearms)
            }
            if whole || region == "torso" || region == "chestpiece" {
                let clothed = region == "chestpiece"
                muscle(shoulder, hip, at: 0.23, span: 0.53, radius: 0.81, gain: clothed ? 0.15 : 0.34, front: .chest, back: .back)
                muscle(shoulder, hip, at: 0.70, span: 0.38, radius: 0.62, gain: clothed ? 0.13 : 0.19, front: .core)
            }
            if whole || region == "thigh" || region == "breeches" {
                muscle(hip, knee, at: 0.54, span: 0.55, radius: 0.69, gain: trousers ? 0.18 : 0.55, front: .quads, back: .hamstrings)
            }
            if whole || (!ride && (region == "thigh" || region == "breeches")) || region == "linen" || region == "belt" {
                muscle(hip, knee, at: 0.06, span: 0.44, radius: 0.72, gain: trousers ? 0.18 : 0.32, front: .glutes)
            }
            if whole || region == "shin" || region == "bootleg" || region == "calf" {
                muscle(knee, ankle, at: 0.38, span: 0.47, radius: 0.51, gain: greaves ? (ride ? 0.40 : 0.19) : 0.48, front: .calves)
            }
            return result
        }

        /// Joint registration from tools/art/wardrobe/{poses,rig,render}.cjs,
        /// in the 6× source frame. Watch uses the same bones at one third size.
        init(_ pose: String, frame: Int, count: Int, far: Bool, whole: Bool) {
            let row = pose == "TrainRowStroke", run = pose == "TrainRunStride", walk = pose == "TrainWalkStride"
            let sit = pose.hasSuffix("Sitting"), stretch = pose.hasSuffix("Standing")
            let wide = pose.contains("Wide"), win = pose == "TrainGhostCheer"
            let lost = pose == "TrainGhostBeaten" && frame == 1
            facing = row || sit ? -1 : 1
            ride = pose == "TrainRideTurn"
            if whole {
                if stretch {
                    let size = wide ? 668.0 / 492 : 1
                    func point(_ x: Double, _ y: Double) -> Point {
                        Point(wide ? 216 : 180, wide ? 740 : 564) + Point(x - 180, y - 564) * size
                    }
                    shoulder = point(166, 192)
                    elbow = point(241, 199)
                    hand = point(328, 187)
                    hip = point(176, 302)
                    knee = point(158, 416)
                    ankle = point(156, 528)
                } else {
                    shoulder = Point(274, 148)
                    elbow = Point(269, 190)
                    hand = Point(320, 201)
                    hip = Point(284, 222)
                    knee = Point(275, 299)
                    ankle = Point(269, 372)
                }
                return
            }

            let tau = 2 * Double.pi
            func move(_ p: Point, _ length: Double, _ angle: Double) -> Point {
                p + Point(cos(angle), sin(angle)) * length
            }
            func joint(_ a: Point, _ b: Point, _ u: Double, _ v: Double, sign: Double = -1) -> Point {
                let delta = b - a, d = hypot(delta.x, delta.y)
                let cosine = (u * u - v * v + d * d) / (2 * d * u)
                return move(a, u, atan2(delta.y, delta.x) + sign * acos(min(1, max(-1, cosine))))
            }
            let f = row ? Self.stroke[frame] : Double(frame) / Double(count)
            let phase = (f + (far ? 0.5 : 0)).truncatingRemainder(dividingBy: 1)
            let side = far ? 1.0 : -1.0
            if ride {
                func bike(_ point: Point) -> Point { Point(300, 409) + (point - Point(320, 607)) * 0.6 }
                let t = phase * tau, toe = 0.115 - 0.14 * cos(t) - 0.07 * sin(t)
                let pedal = move(Point(293, 530), 50, t)
                let foot = pedal + Point(-29 * cos(toe) + 31 * sin(toe), -31 * cos(toe) - 29 * sin(toe))
                let seat = Point(218, 341)
                let arm = Point(295 + 2 * sin(2 * t), 173 + 3 * cos(2 * t)) + (far ? Point(16, -8) : .zero)
                let grip = far ? Point(450, 339) : Point(436, 347)
                shoulder = bike(arm)
                elbow = bike(arm + (grip - arm) * 0.51)
                hand = bike(grip)
                hip = bike(seat)
                knee = bike(joint(seat, foot, 117, 122))
                ankle = bike(foot)
                return
            }
            let u = f < 0.43 ? f / 0.43 : (1 - f) / 0.57
            let p = 0.5 - 0.5 * cos(.pi * u), recovery = f > 0.43 ? sin(.pi * u) : 0
            let bounce = cos(2 * tau * f)
            let rise = walk ? 231 - 4 * cos(2 * tau * (f - 0.24)) : (run ? 237 - 10 * bounce : 230)
            let hips = row ? Point(382 - 59 * p, 321 - 4 * p) : Point(288, rise + (win ? 72 : 0))
            let turn: Double
            if row { turn = 0.32 - 0.61 * p + 0.1 * recovery }
            else if run { turn = 0.145 + 0.03 * bounce }
            else if walk { turn = 0.047 + 0.02 * bounce }
            else { turn = lost ? 0.34 : (sit ? 0.19 : 0) }
            let s = move(hips, 80, turn - .pi / 2) + (far ? Point(7, -4) : Point(-5, 0))
            let e, wrist, foot: Point
            if sit {
                e = hips + (far ? Point(51, -33) : Point(32, -27))
                wrist = hips + (far ? Point(110, -3) : Point(88, -10))
                foot = hips + Point(80 + side * 17, far ? 86 : 92)
            } else if row {
                wrist = Point(525 - 167 * p, 247 + 26 * recovery - 5 * p) + (far ? Point(9, -5) : Point(-2, 0))
                e = joint(s, wrist, 62, 70, sign: 1)
                foot = Point(475 + 15 * (1 - p) + side * 4, 353)
            } else {
                let drive = cos(tau * (phase - 0.075))
                if stretch {
                    e = s + Point(55, far ? 0 : 1)
                    wrist = hips + Point(far ? 122 : 110, -105)
                } else {
                    let swing, bend: Double
                    if run { swing = 1.71 + 0.85 * drive; bend = 1.63 + 0.1 * drive }
                    else if walk { swing = 1.57 + 0.5 * drive; bend = 0.57 }
                    else if win { swing = -1.43 + side * (0.6 + 0.27 * cos(tau * f)); bend = 0.3 }
                    else if lost { swing = 1.47; bend = 0.17 }
                    else { swing = 1.61 + side * 0.14; bend = 0.25 }
                    e = move(s, 56, swing)
                    wrist = move(e, 60, swing - bend)
                }
                if run || walk { foot = Self.foot(run: run, phase: phase) }
                else { foot = Point(288 + side * 26, (win ? 72 : 0) + (stretch ? 390 : 382)) }
            }

            func placed(_ point: Point) -> Point {
                if row { return Point(864 - point.x, point.y) }
                if sit {
                    let origin = wide ? Point(288, 354) : Point(246, 294)
                    return origin + (point - hips) * Point(-1, 1) * (wide ? 1.78 : 1.32)
                }
                if stretch {
                    return (wide ? Point(216, 390) : Point(180, 309)) + (point - hips) * (wide ? 1.97 : 1.45)
                }
                return point
            }
            let h = hips + Point(side * 3, 0)
            shoulder = placed(s)
            elbow = placed(e)
            hand = placed(wrist)
            hip = placed(h)
            knee = placed(joint(h, foot, row ? 82 : 81, row ? 84 : 82))
            ankle = placed(foot)
        }

        private static let stroke = [0, 0.073333, 0.146667, 0.22, 0.273333, 0.326667, 0.38, 0.453333, 0.526667, 0.6, 0.733333, 0.866667]

        /// Ankle positions at the twelve sampled phases, including ground contact.
        private static func foot(run: Bool, phase: Double) -> Point {
            let index = Int((phase * 12).rounded()) % 12
            return (run ? running : walking)[index]
        }
        private static let running = [
            Point(360.0, 369.8), Point(351.8, 384.9), Point(321.6, 385.9), Point(289.8, 385.5),
            Point(258.3, 383.3), Point(228.8, 371.0), Point(201.0, 344.7), Point(197.5, 305.2),
            Point(219.8, 278.2), Point(266.0, 273.9), Point(318.8, 299.1), Point(353.7, 343.7),
        ]
        private static let walking = [
            Point(357.0, 383.9), Point(337.8, 385.6), Point(317.6, 386.0), Point(297.2, 386.0),
            Point(276.7, 386.0), Point(256.3, 386.0), Point(239.5, 378.2), Point(225.8, 368.6),
            Point(224.2, 351.1), Point(262.1, 346.7), Point(302.0, 358.7), Point(338.5, 369.8),
        ]
    }
}
