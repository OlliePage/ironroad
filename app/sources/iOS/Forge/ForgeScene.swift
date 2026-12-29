import SwiftUI

/// Draws the forge as its engine has it: the room, the anvil and its channel,
/// the metal, the hammer, and everything that flies.
///
/// The numbers are in the points of the approved iPhone picture, measured from
/// the middle of the anvil's face, and `scale` sizes the whole of it.
struct ForgeScene: View {
    let forge: ForgeEngine
    let moment: Double
    let contact: CGPoint
    let scale: CGFloat
    var ground = IronroadStyle.background
    /// The iPhone's picture fades into the page at its head and foot. A panel
    /// that frames the picture itself leaves this out.
    var fadesIntoPage = true
    let art: ForgeArt

    var body: some View {
        Canvas { context, size in
            Painter(forge: forge, art: art, context: context, size: size, contact: contact, scale: scale,
                    ground: ground, fades: fadesIntoPage).paint()
        }
        .allowsHitTesting(false)
    }
}

@MainActor
private struct Painter {
    let forge: ForgeEngine
    let art: ForgeArt
    let context: GraphicsContext
    let size: CGSize
    let contact: CGPoint
    let scale: CGFloat
    let ground: Color
    let fades: Bool

    /// The painted anvil's face is here in the room's picture, which is drawn 402 wide.
    private let picture = CGRect(x: -200.2, y: -388.7, width: 402, height: 603)

    func paint() {
        let camera = forge.camera, zoom = camera.zoom * (1 + camera.kick)
        var screen = context
        screen.translateBy(x: contact.x, y: contact.y)
        screen.scaleBy(x: scale, y: scale)
        var world = screen
        world.translateBy(x: sin(camera.time * 91) * camera.shake * 0.55, y: camera.y + cos(camera.time * 73) * camera.shake)
        world.scaleBy(x: zoom, y: zoom)

        if forge.phase == .counting || forge.phase == .forging && forge.current == nil { readyPictures(screen) }
        paintRoom(world)
        paintShadowAndRings(world)
        paintChannel(world)
        paintMetal(world)
        if let coin = forge.rising, coin.y > -30 { paintRising(coin, world) }
        paintHammers(world)
        paintHeat(world)
        paintPuffs(world)
        paintNuggets(world)
        paintSparks(world)
        if let coin = forge.rising, coin.y <= -30 { paintRising(coin, world) }

        if fades { paintFades() }
        if forge.flash > 0.4 {
            glow(art.orange, screen, 0, camera.y - 20, 420, 420, (forge.flash - 0.4) * 0.42, adds: true)
        }
        paintPouch(screen)
        for coin in forge.coins { paintFlying(coin, screen) }
    }

    /// The first drawing of a large picture takes a moment. Each is drawn once
    /// behind the room while the XP counts up, or before the first blow where it
    /// has been counted already, so that no blow has to wait.
    private func readyPictures(_ screen: GraphicsContext) {
        for picture in art.heldBack { screen.draw(picture, in: CGRect(x: 0, y: 0, width: 40, height: 40)) }
    }

    // MARK: Pieces

    private func glow(_ image: Image, _ context: GraphicsContext, _ x: Double, _ y: Double, _ rx: Double, _ ry: Double,
                      _ alpha: Double, adds: Bool) {
        guard alpha > 0.003 else { return }
        draw(image, context, CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2), alpha, adds: adds)
    }

    private func draw(_ image: Image, _ context: GraphicsContext, _ rect: CGRect, _ alpha: Double = 1, adds: Bool = false) {
        guard alpha > 0.003 else { return }
        var layer = context
        layer.opacity *= min(1, alpha)
        if adds { layer.blendMode = .plusLighter }
        layer.draw(image, in: rect)
    }

    private func paintRoom(_ world: GraphicsContext) {
        draw(art.room, world, picture)
        if fades {
            let head = CGRect(x: picture.minX - 2, y: picture.minY - 1, width: picture.width + 4, height: 111)
            world.fill(Path(head), with: .linearGradient(Gradient(colors: [ground, ground.opacity(0)]),
                                                         startPoint: head.origin, endPoint: CGPoint(x: head.minX, y: head.maxY)))
        }
        // The torches breathe.
        let t = forge.realTime, pixel = 402 / 1024.0
        let flicker = 0.75 + 0.16 * sin(t * 11) + 0.12 * sin(t * 17.3 + 1) + 0.08 * sin(t * 31)
        for x in [42.0, 982] {
            glow(art.orange, world, picture.minX + x * pixel, picture.minY + 480 * pixel, 78, 92, 0.34 * flicker * forge.room, adds: true)
            glow(art.hot, world, picture.minX + x * pixel, picture.minY + 466 * pixel, 13, 19, 0.35 * flicker * forge.room, adds: true)
        }
        // The room falls away, and the metal lights it.
        if forge.room < 1 {
            world.fill(Path(CGRect(x: -1_200, y: -1_000, width: 2_400, height: 2_000)),
                       with: .color(Color(red: 0.027, green: 0.02, blue: 0.012).opacity((1 - forge.room) * 0.94)))
        }
        draw(art.litRoom, world, picture, forge.light * 0.62, adds: true)
        if forge.light > 1 { draw(art.litRoom, world, picture, min(0.7, (forge.light - 1) * 0.6), adds: true) }
        glow(art.orange, world, 0, 2, 118, 36, forge.light * 0.75, adds: true)
    }

    private func paintShadowAndRings(_ world: GraphicsContext) {
        let hammer = forge.hammer
        if hammer.alpha > 0, hammer.angle < 60 {
            let near = 1 - hammer.angle / 60
            glow(art.shadow, world, 8 + hammer.angle * 0.9, 3, mix(96, 58, near), mix(24, 13, near), 0.75 * near * hammer.alpha, adds: false)
        }
        guard !forge.rings.isEmpty else { return }
        var face = world
        face.clip(to: Path(CGRect(x: -107, y: -31, width: 214, height: 57)))
        face.blendMode = .plusLighter
        for ring in forge.rings {
            let u = min(1, ring.age / 0.5), e = easeOut(u), rx = 36 + e * 88 * ring.power, ry = 13 + e * 30 * ring.power
            face.stroke(Path(ellipseIn: CGRect(x: -rx, y: 2 - ry, width: rx * 2, height: ry * 2)),
                        with: .color(Color(red: 1, green: 0.784, blue: 0.451).opacity((1 - u) * (1 - u) * 0.3 * ring.power)),
                        lineWidth: (1 - u) * 9 + 1)
        }
    }

    /// Effort runs along the front of the anvil to the shape of the coin it is making.
    private func paintChannel(_ world: GraphicsContext) {
        let gauge = forge.gauge
        guard gauge.alpha > 0 else { return }
        var channel = world
        channel.opacity *= gauge.alpha
        let x = -44.0, y = 33.0, length = 100.0, height = 8.0
        let dark = Color(red: 0.043, green: 0.031, blue: 0.02)
        channel.fill(Path(roundedRect: CGRect(x: x - 2, y: y - 1, width: length + 4, height: height + 4), cornerRadius: 5),
                     with: .color(Color(red: 1, green: 0.745, blue: 0.431).opacity(0.22)))
        channel.fill(Path(roundedRect: CGRect(x: x - 2, y: y - 2, width: length + 4, height: height + 4), cornerRadius: 5), with: .color(dark))
        let run = length * min(1, max(0, gauge.full > 0.6 ? 1 : gauge.fill))
        if run > 1 {
            channel.fill(Path(roundedRect: CGRect(x: x, y: y, width: run, height: height), cornerRadius: min(3, run / 2)),
                         with: .linearGradient(Gradient(colors: [Color(red: 1, green: 0.847, blue: 0.451), Color(red: 1, green: 0.604, blue: 0.173),
                                                                 Color(red: 0.769, green: 0.314, blue: 0.059)]),
                                               startPoint: CGPoint(x: 0, y: y), endPoint: CGPoint(x: 0, y: y + height)))
            channel.fill(Path(CGRect(x: x + max(0, run - 2.5), y: y + 1, width: 2.5, height: height - 2)),
                         with: .color(Color(red: 1, green: 0.98, blue: 0.863).opacity(0.9)))
            let breath = forge.phase == .done ? 1 : 0.85 + 0.15 * sin(forge.realTime * 6)
            glow(art.orange, channel, x + run / 2, y + 4, run / 2 + 16, 20, 0.55 * breath, adds: true)
            glow(art.hot, channel, x + run, y + 4, 13, 13, 0.7, adds: true)
            glow(art.hot, channel, x + length / 2, y + 4, length * 0.8, 26, gauge.full, adds: true)
        }
        channel.fill(Path(ellipseIn: CGRect(x: x + length + 3, y: y - 9, width: 26, height: 26)), with: .color(dark))
        draw(art.coin, channel, CGRect(x: x + length + 5, y: y - 7, width: 22, height: 22), 0.34)
        if gauge.full > 0 {
            draw(art.coinHot, channel, CGRect(x: x + length + 4, y: y - 8, width: 24, height: 24), gauge.full)
            glow(art.hot, channel, x + length + 16, y + 4, 30, 30, gauge.full, adds: true)
        }
    }

    private func paintMetal(_ world: GraphicsContext) {
        let metal = forge.metal
        guard metal.alpha > 0, metal.size > 0 else { return }
        let pressed = forge.hammer.alpha > 0 && forge.hammer.angle < 4 && forge.hasStruck ? 0.16 * (1 - forge.hammer.angle / 4) : 0
        let squash = metal.squash.value - pressed, cell = 136 * metal.size
        let width = cell * (1 - squash * 0.5), height = cell * (1 + squash) * [0.95, 0.86, 0.8][metal.stage]
        var place = world
        place.translateBy(x: 0, y: mix(9, 19, metal.size))
        glow(art.shadow, place, 0, -9 * metal.size, 64 * metal.size, 20 * metal.size, 0.8 * metal.alpha, adds: false)
        let rect = CGRect(x: -width / 2, y: -height * 0.775, width: width, height: height)
        draw(art.metal[metal.stage], place, rect, metal.alpha)
        let heat = min(1, [0.4, 0.34, 0.2][metal.stage] + forge.flash * 0.6) * (0.9 + 0.1 * sin(forge.realTime * 9))
        draw(art.hotMetal[metal.stage], place, rect, metal.alpha * heat, adds: true)
    }

    private func paintHammers(_ world: GraphicsContext) {
        let hammer = forge.hammer
        guard hammer.alpha > 0 else { return }
        // The fast part of the swing is smeared, as a camera would see it.
        if hammer.speed > 2.2, !forge.isStopped {
            for ghost in stride(from: 5.0, to: 0, by: -1) {
                paintHammer(world, angle: hammer.angle + hammer.speed * ghost * 0.42, alpha: hammer.alpha * 0.17 * (1 - ghost / 7))
            }
        }
        // What it stands on is dark close under it.
        if hammer.angle < 14 {
            let near = 1 - hammer.angle / 14
            glow(art.shadow, world, 1, hammerFoot + 3, 54, 11, 0.95 * near * hammer.alpha, adds: false)
        }
        paintHammer(world, angle: hammer.angle, alpha: hammer.alpha)
    }

    /// Where the head comes down: on top of the metal, or on the bare anvil.
    private var hammerFoot: Double {
        let metal = forge.metal
        return metal.alpha > 0 ? mix(3, [-24, -12, -8][metal.stage], metal.size) - metal.squash.value * 8 : 3
    }

    /// The hand is off the right of the screen, and everything turns about it.
    private func paintHammer(_ world: GraphicsContext, angle: Double, alpha: Double) {
        guard alpha > 0.003 else { return }
        let grip = 268.0, top = hammerFoot
        var place = world
        place.opacity *= alpha
        place.translateBy(x: grip + forge.hammer.x - angle * 0.55, y: top + 18 - angle * 1.55)
        place.rotate(by: .degrees(angle))
        place.translateBy(x: -grip, y: -18)
        place.scaleBy(x: 0.2222 / 0.6, y: 0.2222 / 0.6)
        let rect = CGRect(x: -204, y: -411, width: 893, height: 517)
        let lit = min(1, max(0, forge.light * 1.1 + forge.flash)) * min(1, max(0, 1 - angle / 75))
        // The striking face shows as the hammer lifts. A sliver of it stays when it lands: without
        // its lower edge the head ends in a straight cut, as if it had gone into the anvil.
        var face = place
        face.scaleBy(x: 1, y: min(1, max(0.13, angle / 30)))
        draw(art.face, face, rect)
        draw(art.darkFace, face, rect, (1 - lit) * 0.8)
        draw(art.hotFace, face, rect, lit * 0.26, adds: true)
        draw(art.hammer, place, rect)
        draw(art.darkHammer, place, rect, (1 - lit) * 0.62)
        draw(art.hotHammer, place, rect, lit * 0.95, adds: true)
    }

    private func paintHeat(_ world: GraphicsContext) {
        let metal = forge.metal, flash = forge.flash
        if metal.alpha > 0 {
            glow(art.orange, world, 0, -14, 92 * metal.size + 20, 54 * metal.size + 10, 0.5 * metal.size, adds: true)
        }
        if flash > 0 {
            glow(art.hot, world, 0, -6, 60 + 150 * flash, 34 + 92 * flash, flash * 1.1, adds: true)
            glow(art.white, world, 0, -4, 40 + 70 * flash, 8 + 16 * flash, flash * 1.4, adds: true)
        }
    }

    private func paintPuffs(_ world: GraphicsContext) {
        var added = world
        added.blendMode = .plusLighter
        for puff in forge.puffs {
            let u = puff.age / puff.life
            switch puff.kind {
            case .hot:
                let r = puff.radius * (1.25 - u * 0.8)
                glow(art.hot, world, puff.x, puff.y, r, r, puff.alpha * (1 - u), adds: true)
            case .smoke:
                glow(art.smoke, world, puff.x, puff.y, puff.radius * (0.7 + u * 1.6), puff.radius * (0.6 + u * 1.3),
                     puff.alpha * 0.34 * (1 - u) * min(1, u * 8), adds: false)
            case .ember(let phase):
                let alpha = puff.alpha * sin(u * .pi) * (0.55 + 0.45 * sin(phase + puff.age * 5))
                added.fill(Path(CGRect(x: puff.x + sin(phase + puff.age) * 8, y: puff.y, width: puff.radius, height: puff.radius)),
                           with: .color(Color(red: 1, green: 0.604, blue: 0.235).opacity(max(0, alpha))))
            }
        }
    }

    private func paintNuggets(_ world: GraphicsContext) {
        for nugget in forge.nuggets {
            let r = nugget.radius * 1.42, rect = CGRect(x: -r, y: -r * 0.98, width: 2 * r, height: 2 * r)
            var place = world
            place.translateBy(x: nugget.x, y: nugget.y)
            place.rotate(by: .radians(nugget.spin))
            draw(art.metal[0], place, rect)
            draw(art.hotMetal[0], place, rect, 0.6, adds: true)
            glow(art.hot, world, nugget.x, nugget.y, nugget.radius * 2, nugget.radius * 2, 0.5, adds: true)
        }
    }

    /// Sparks are short chains of square pixels, white to amber to red. Those of
    /// one colour and brightness are filled together, since a blow throws hundreds.
    private func paintSparks(_ world: GraphicsContext) {
        guard !forge.sparks.isEmpty else { return }
        let colours = [Color(red: 1, green: 0.984, blue: 0.902), Color(red: 1, green: 0.886, blue: 0.478),
                       Color(red: 1, green: 0.624, blue: 0.184), Color(red: 0.847, green: 0.282, blue: 0.102)]
        let shades = 10
        var paths = Array(repeating: Path(), count: colours.count * (shades + 1))
        for spark in forge.sparks {
            let u = spark.age / spark.life, speed = max(1, hypot(spark.vx, spark.vy))
            let links = min(7, max(1, Int((speed / 70).rounded())))
            let colour = u < 0.18 ? 0 : u < 0.42 ? 1 : u < 0.7 ? 2 : 3
            for link in 0..<links {
                let alpha = (1 - u * u) * (1 - Double(link) / Double(links + 1))
                let back = Double(link) * spark.size * 1.05 / speed
                paths[colour * (shades + 1) + Int(max(0, alpha) * Double(shades))].addRect(
                    CGRect(x: spark.x - spark.vx * back, y: spark.y - spark.vy * back, width: spark.size, height: spark.size))
            }
        }
        var added = world
        added.blendMode = .plusLighter
        for (index, path) in paths.enumerated() where !path.isEmpty {
            let alpha = (Double(index % (shades + 1)) + 0.5) / Double(shades)
            added.fill(path, with: .color(colours[index / (shades + 1)].opacity(min(1, alpha))))
        }
    }

    // MARK: Coins

    private func paintRising(_ coin: ForgeEngine.RisingCoin, _ world: GraphicsContext) {
        let t = forge.realTime, isUp = coin.y <= -30
        if isUp { glow(art.orange, world, 0, coin.y, coin.radius * 2.5, coin.radius * 2.5, 0.7, adds: true) }
        paintCoin(world, 0, coin.y + (isUp ? sin(t * 1.7) * 3 : 0), radius: coin.radius * (isUp ? 1 + 0.16 * coin.pop : 1),
                  tilt: coin.tilt + (forge.phase == .done ? sin(t * 1.1) * 0.28 : 0), roll: 0,
                  heat: isUp ? max(coin.heat, coin.pop * 0.8) : coin.heat)
    }

    /// Coins in the air belong to the screen, above everything.
    private func paintFlying(_ coin: ForgeEngine.FlyingCoin, _ screen: GraphicsContext) {
        guard coin.age > 0 else { return }
        let u = min(1, coin.age / coin.duration), camera = forge.camera, pouch = forge.places.pouch
        let x = mix(coin.x * camera.zoom, pouch.x + 2, ease(u)) + sin(u * .pi) * coin.side * 0.55
        let y = mix(camera.y + coin.y * camera.zoom, pouch.y - 38, u * u) - sin(min(1, u * 1.06) * .pi) * coin.up
        var place = screen
        if u > 0.9 { place.opacity *= (1 - u) * 10 }
        paintCoin(place, x, y, radius: 15 * mix(1.25, 0.92, u), tilt: coin.angle + coin.age * coin.spin, roll: coin.roll,
                  heat: max(0, 0.7 - u * 1.6))
    }

    private func paintCoin(_ context: GraphicsContext, _ x: Double, _ y: Double, radius: Double, tilt: Double, roll: Double, heat: Double) {
        let turn = max(0.03, abs(cos(tilt))), thickness = radius * 0.2 * abs(sin(tilt))
        let layers = max(1, Int((thickness / 0.7).rounded(.up)))
        let rect = CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)
        var place = context
        place.translateBy(x: x, y: y)
        place.rotate(by: .radians(roll))
        for layer in stride(from: layers, to: 0, by: -1) {
            var edge = place
            edge.translateBy(x: 0, y: thickness * Double(layer) / Double(layers))
            edge.scaleBy(x: 1, y: turn)
            draw(layer % 2 == 1 || radius < 20 ? art.coinEdge : art.coinRim, edge, rect)
        }
        place.scaleBy(x: 1, y: turn)
        draw(art.coin, place, rect)
        draw(art.coinGlow, place, rect, heat, adds: true)
        draw(art.coinRed, place, rect, heat, adds: true)
        // A glint as the face turns through the light.
        if radius < 30 { draw(art.coinHot, place, rect, pow(max(0, 1 - abs(turn - 0.72) * 5), 2) * 0.7, adds: true) }
    }

    private func paintPouch(_ screen: GraphicsContext) {
        let pouch = forge.pouch, place = forge.places.pouch
        guard pouch.alpha > 0 else { return }
        let width = 126 * (1 - pouch.squash.value * 0.6), height = 125 * (1 + pouch.squash.value)
        glow(art.shadow, screen, place.x, place.y + 58, 74, 17, 0.9 * pouch.alpha, adds: false)
        draw(art.pouch, screen, CGRect(x: place.x - width / 2, y: place.y + 62 - height, width: width, height: height), pouch.alpha)
        glow(art.hot, screen, place.x + 2, place.y - 34, 50, 34, pouch.pulse * 0.6, adds: true)
    }

    /// The scene sinks into the page at its head and foot.
    private func paintFades() {
        let stops: [Gradient.Stop] = [.init(color: ground, location: 0), .init(color: ground.opacity(0.86), location: 0.04),
                                      .init(color: ground.opacity(0), location: 0.3), .init(color: ground.opacity(0), location: 0.74),
                                      .init(color: ground.opacity(0.93), location: 0.92), .init(color: ground, location: 1)]
        context.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(Gradient(stops: stops), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
    }
}
