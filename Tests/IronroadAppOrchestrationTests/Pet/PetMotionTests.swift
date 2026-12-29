import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

/// The pets, as their files have them, on the first region's own road.
@Suite("The pet on the road")
struct PetMotionTests {
    enum Animal: String, CaseIterable { case fox, deer }

    private static let rigs = Result {
        try Dictionary(uniqueKeysWithValues: Animal.allCases.map { animal -> (Animal, PetRig) in
            let file = TravellerModels.root.appendingPathComponent("assets/pets/\(animal.rawValue).glb")
            let manner = PetModels.manners[animal.rawValue] ?? PetManner()
            return (animal, try PetBody(Data(contentsOf: file), manner: manner).rig)
        })
    }
    private static let world = Result { try VistaWorld(region: .lowlands) }

    private func rig(_ animal: Animal) throws -> PetRig { try #require(try Self.rigs.get()[animal]) }

    private func place(_ alongMM: Int) throws -> VistaLie {
        try #require(try Self.world.get().pet(behindMM: alongMM))
    }

    @Test("It is 0.90 m behind the traveller and 0.35 m to their left, even where the road begins")
    func behind() throws {
        let world = try Self.world.get()
        let middles = (0..<world.route.lastStop).map { world.route.alongMM(stop: $0) + 60_000 }
        for alongMM in [0, 400] + middles {
            let pet = try place(alongMM)
            let road = try #require(try world.lie(alongMM: alongMM))
            let off = SIMD3<Double>(pet.position) - SIMD3<Double>(road.position)
            #expect(abs(off.dot(SIMD3<Double>(road.left)) - 0.35) < 0.1, "at \(alongMM)")
            #expect(abs(off.dot(road.way) + 0.90) < 0.05, "at \(alongMM)")
        }
    }

    @Test("A paw stays where it is put down, through a stop, uphill and to a stand", arguments: Animal.allCases, [1, 4, 8])
    func steps(_ animal: Animal, past stop: Int) throws {
        let rig = try self.rig(animal)
        let from = try Self.world.get().route.alongMM(stop: stop) - 4_500
        let walk = try #require(VistaWalk(fromMM: from, toMM: from + 9_000))
        var motion = PetMotion()
        var before: [PetMotion.Print] = []
        var landed = 0
        for frame in 0...Int((walk.seconds + 1) * 60) {
            let lie = try place(walk.moment(at: Double(frame) / 60).alongMM)
            let stance = rig.stance(motion.advance(.init(seconds: 1.0 / 60, place: lie), rig: rig))
            for (index, paw) in motion.prints.enumerated() {
                // The leg reaches as far as the paw has been put.
                let drawn = lie.point(rig.sole(of: rig.legs[index], in: stance))
                #expect((drawn - paw.at).long < 0.005, "\(rig.legs[index].corner) at frame \(frame)")
                guard paw.isDown, !before.isEmpty else { continue }
                if !before[index].isDown { landed += 1 } else { #expect(paw.at == before[index].at) }
            }
            #expect(motion.prints.filter(\.isDown).count >= 2)
            before = motion.prints
        }
        // It trots: four steps to every stride of its own, and a few to set off and stop.
        #expect(Double(landed) > 4 * 9 / rig.stride - 8 && Double(landed) < 4 * 9 / rig.stride + 16)
        // Stopped, it stands square and goes nowhere.
        let last = try place(from + 9_000)
        #expect(!motion.isGoing && motion.isUp)
        for (leg, paw) in zip(rig.legs, motion.prints) {
            #expect(paw.isDown && (paw.at - last.point(leg.paw)).long < 0.05 * rig.height)
        }
    }

    @Test("It settles as they do, and on the player's return begins to rise 0.4 s before them",
          arguments: [CampState.seated, .unpacked, .camped])
    func camp(_ camp: CampState) throws {
        let (rig, lie) = (try self.rig(.fox), try place(60_000))
        let theirs = try TravellerModels.wardrobe.get().rig
        let build = TravellerBuild(AvatarChannels(levels: [:]))
        for hasPet in [true, false] {
            var (pet, traveller, lead) = (PetMotion(), TravellerMotion(in: camp), PetLead())
            var (petRose, theyRose): (Int?, Int?) = (nil, nil)
            for frame in -30..<120 {
                let now = frame < 0 ? camp : .standing
                _ = pet.advance(.init(seconds: 1.0 / 60, place: lie, camp: now), rig: rig)
                let told = lead.advance(to: now, hasPet: hasPet, seconds: 1.0 / 60)
                _ = try traveller.advance(.init(seconds: 1.0 / 60, camp: told), rig: theirs, build: build)
                if frame < 0 { #expect(pet.posture != .standing && !pet.isUp && !traveller.isUp) }
                if petRose == nil, pet.posture == .standing { petRose = frame }
                if theyRose == nil, traveller.movement != camp.idleClip { theyRose = frame }
            }
            #expect(petRose == 0 && pet.isUp)
            let after = try #require(theyRose)
            #expect(hasPet ? (23...25).contains(after) : after == 0)
        }
    }

    @Test("A deer never sits. Up again, it draws out each hind leg in turn, unless a walk cuts that short",
          arguments: [false, true])
    func stretch(isCutShort: Bool) throws {
        let rig = try self.rig(.deer)
        let hind = rig.legs.indices.filter { !rig.legs[$0].corner.isFront }
        let walk = try #require(VistaWalk(fromMM: 60_000, toMM: 69_000))
        var motion = PetMotion()
        var furthest = [0.0, 0.0]
        for frame in -30..<360 {
            // The walk is asked for two seconds after the player is back.
            let hasLeft = isCutShort && frame > 120
            let lie = try place(hasLeft ? walk.moment(at: Double(frame - 120) / 60).alongMM : 60_000)
            let pose = motion.advance(
                .init(seconds: 1.0 / 60, place: lie, camp: frame < 0 ? .seated : .standing), rig: rig)
            #expect(motion.posture == (frame < 0 ? .lying : .standing))
            guard motion.isUp else { continue }
            let stance = rig.stance(pose)
            for (leg, print) in zip(rig.legs, motion.prints) where print.isDown {
                let drawn = lie.point(rig.sole(of: leg, in: stance))
                #expect((drawn - print.at).long < 0.005, "\(leg.corner) at frame \(frame)")
            }
            guard !hasLeft else { continue }
            let out = hind.map { rig.legs[$0].paw.z - lie.local(motion.prints[$0].at).z }
            #expect(out.filter { $0 > 0.01 }.count <= 1)
            furthest = zip(furthest, out).map { max($0, $1) }
        }
        #expect(abs(furthest[0] - 0.4 * rig.height) < 0.001)
        #expect(abs(furthest[1] - (isCutShort ? 0 : 0.4 * rig.height)) < 0.001)
        #expect(motion.isGoing == isCutShort)
    }

    @Test("At rest nothing of it is under the ground", arguments: Animal.allCases, PetPosture.allCases)
    func postures(_ animal: Animal, _ posture: PetPosture) throws {
        let rig = try self.rig(animal)
        // No animal with hooves sits.
        guard !rig.manner.isHoofed || posture != .sitting else { return }
        let shape = posture.shape(rig)
        let paws = rig.legs.map { leg -> PetRig.Paw in
            var paw = shape.paw(leg.corner)
            paw.at += leg.paw
            return paw
        }
        let stance = rig.stance(rig.pose(shape, paws: paws))
        for (joint, place) in zip(rig.joints, stance.places).dropFirst() { #expect(place.y > 0, "\(joint.name)") }
        for leg in rig.legs { #expect(abs(rig.sole(of: leg, in: stance).y) < 0.005) }
        let hips = try #require(rig.number(of: "pet_hips"))
        let high = stance.places[hips].y / rig.height
        #expect(posture == .standing ? abs(high - 1) < 0.001 : high < 0.5)
    }
}
