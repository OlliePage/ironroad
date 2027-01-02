import CryptoKit
import IronroadCore
import os
import UIKit
import XCTest

@testable import Ironroad

final class OwnBodyArtTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    func testMotionGrowsTheTrainedMuscleBetweenPaintedSizes() throws {
        let art = OwnBodyArt.shipped
        func frame(_ skill: Skill, _ level: Int) throws -> [UInt8] {
            let figure = art.figure("TrainGhostCheer", of: OwnBody(levels: [skill: level]))
            let image = try XCTUnwrap(figure.drawings.first?.cgImage)
            XCTAssertEqual(figure.margin, 12)
            return try pixels(image)
        }
        // The upper arms are raised clear of the legs in the first cheer.
        let start = try frame(.biceps, 1), middle = try frame(.biceps, 31), strong = try frame(.biceps, 80)
        func area(_ bytes: [UInt8]) -> Int {
            stride(from: 3, to: bytes.count, by: 4).reduce(0) { $0 + Int(bytes[$1]) }
        }
        XCTAssertLessThan(area(start), area(middle))
        XCTAssertLessThan(area(middle), area(strong))
        XCTAssertFalse(strong == (try frame(.triceps, 80)))
        XCTAssertTrue(start.suffix(start.count / 3) == strong.suffix(strong.count / 3))
    }

    func testVerifiedGearFollowsTheLegWhileTheFootStaysPlanted() throws {
        let pose = "TrainRunPaused"
        let book = BodyArtBook(pictures: [pose: [
            .init(name: "near-breeches", skills: [.quads, .hamstrings, .glutes], stages: [1, 20],
                  slot: .legs, items: ["leather_leggings"]),
            .init(name: "near-foot")
        ]], scales: [pose: 2])
        try JSONEncoder().encode(book).write(to: folder.appendingPathComponent("book.json"))
        let art = OwnBodyArt(folder: folder, baseOnly: true)
        let size = CGSize(width: 192, height: 136)
        let leg = try XCTUnwrap(sheetImage(size) {
            UIColor.blue.setFill()
            UIRectFill(CGRect(x: 89, y: 77, width: 16, height: 26))
        }.pngData())
        let foot = try XCTUnwrap(sheetImage(size) {
            UIColor.red.setFill()
            UIRectFill(CGRect(x: 84, y: 125, width: 15, height: 8))
        }.pngData())
        func picture(_ level: Int) throws -> [UInt8] {
            let body = OwnBody(levels: [.quads: level], worn: [.legs: "leather_leggings"])
            let figure = try XCTUnwrap(art.figure(pose, of: body, layers: [leg, foot]))
            return try pixels(XCTUnwrap(figure.drawings.first?.cgImage))
        }
        let start = try picture(1), trained = try picture(50)
        XCTAssertFalse(start == trained)
        XCTAssertTrue(start.suffix(192 * 4 * 12) == trained.suffix(192 * 4 * 12))
    }

    /// The stand-in's own daylight is given as a body, so the nine lights made from it have to be the nine that were painted.
    func testRestingBodyIsLitAsTheRoadIs() throws {
        for name in ["RestRoadTallSitting", "RestRoadTallStanding", "RestRoadWideSitting", "RestRoadWideStanding"] {
            let standIn = art([:]).figure(name, of: OwnBody(levels: [:]))
            XCTAssertEqual([standIn.drawings.count, Int(standIn.margin)], [9, 0])
            let day = standIn.drawings[8], size = CGSize(width: day.size.width + 24, height: day.size.height + 12)
            try write(sheet(size) { day.draw(at: CGPoint(x: 12, y: 12)) }, "\(name)/figure.png")
            let own = art([name: [.init(name: "figure")]]).figure(name, of: OwnBody(levels: [:]))
            XCTAssertEqual([own.drawings.count, Int(own.margin)], [9, 12])
            for (made, painted) in zip(own.drawings, standIn.drawings) {
                let inside = try XCTUnwrap(made.cgImage?.cropping(to: CGRect(origin: CGPoint(x: 12, y: 12), size: day.size)))
                // Red cannot go over 255, so by day the brightest skin is a little less red than it was painted from.
                let off = zip(zip(try pixels(inside), try pixels(XCTUnwrap(painted.cgImage))), try pixels(XCTUnwrap(day.cgImage))).filter { pair, day in
                    abs(Int(pair.0) - Int(pair.1)) > (day == 255 ? 9 : 3)
                }
                XCTAssertEqual(off.count, 0, name)
            }
        }
    }

    func testLayersLieOneOverAnother() throws {
        try write(paused(.red, height: 68), "TrainRunPaused/body.png")
        try write(paused(.blue, height: 10), "TrainRunPaused/hat-leather_hood.png")
        let art = art(["TrainRunPaused": [.init(name: "body"), .init(name: "hat", slot: .head, items: ["leather_hood"])]])
        let bare = try pixels(XCTUnwrap(art.sheet("TrainRunPaused", of: OwnBody(levels: [:]))))
        let dressed = try pixels(XCTUnwrap(art.sheet("TrainRunPaused", of: OwnBody(levels: [:], worn: [.head: "leather_hood"]))))
        XCTAssertEqual(Array(bare[0..<4]), [255, 0, 0, 255])
        XCTAssertEqual(Array(dressed[0..<4]), [0, 0, 255, 255])
        XCTAssertEqual(Array(dressed.suffix(4)), [255, 0, 0, 255])
    }

    func testDownloadedLayerReplacesTheCompleteBundledFigure() async throws {
        let pose = "TrainRunPaused"
        let body = OwnBody(levels: [.chest: 80], worn: [.head: "leather_hood"])
        let fixture = try wardrobeFixture(pose)
        let cache = try WardrobeCache(local: folder, player: "alice", root: fixture.cacheRoot)
        let ready = WardrobeReady(scope: "alice", body: body, cache: cache)

        let initial = await ready.figure(pose, using: fixture.art)
        XCTAssertNil(initial)
        let base = fixture.art.figure(pose, of: body)
        let frame = try XCTUnwrap(base.drawings.first)
        XCTAssertEqual(frame.size, CGSize(width: 96, height: 68))
        XCTAssertEqual(base.margin, 12)
        XCTAssertEqual(Array(try pixels(XCTUnwrap(frame.cgImage)).prefix(4)), [255, 0, 0, 255])

        try await cache.prepare([pose], of: body) { _ in fixture.hat }
        let downloaded = await ready.figure(pose, using: fixture.art)
        let dressed = try XCTUnwrap(downloaded)
        let dressedFrame = try XCTUnwrap(dressed.drawings.first)
        XCTAssertEqual(dressedFrame.size, frame.size)
        XCTAssertEqual(dressed.margin, base.margin)
        let actual = try pixels(XCTUnwrap(dressedFrame.cgImage))
        XCTAssertEqual(Array(actual.prefix(4)), [0, 0, 255, 255])
        XCTAssertEqual(Array(actual.suffix(4)), [255, 0, 0, 255])
    }

    func testRivalDressesAfterReconnectAndKeepsTheVerifiedKitOffline() async throws {
        let pose = "TrainRunPaused"
        let fixture = try wardrobeFixture(pose)
        let cache = try WardrobeCache(local: folder, player: "alice", root: fixture.cacheRoot)
        let attempts = OSAllocatedUnfairLock(initialState: 0)
        let player = WardrobeSession.Player(scope: "alice", cache: cache, fetch: { _ in
            let attempt = attempts.withLock { $0 += 1; return $0 }
            guard attempt > 1 else { throw URLError(.networkConnectionLost) }
            return fixture.hat
        }, poses: [pose])
        let body = OwnBody(levels: [:], worn: [.head: "leather_hood"])
        let dressed = await player.rivalFigure(pose, of: body, using: fixture.art)
        let image = try XCTUnwrap(dressed?.drawings.first?.cgImage)
        XCTAssertEqual(Array(try pixels(image).prefix(4)), [0, 0, 255, 255])
        let reopened = try WardrobeCache(local: folder, player: "alice", root: fixture.cacheRoot)
        let layers = try await reopened.layers(pose, of: body)
        XCTAssertEqual(layers.last, fixture.hat)
        XCTAssertEqual(attempts.withLock { $0 }, 2)
    }

    func testPreparedWardrobeIsOfflineAndAccountScoped() async throws {
        let pose = "TrainRunPaused"
        let body = OwnBody(levels: [:], worn: [.head: "leather_hood"])
        let fixture = try wardrobeFixture(pose)
        let alice = try WardrobeCache(local: folder, player: "alice", root: fixture.cacheRoot)
        try await alice.prepare([pose], of: body) { _ in fixture.hat }

        let reopened = try WardrobeCache(local: folder, player: "alice", root: fixture.cacheRoot)
        try await reopened.prepare([pose], of: body)
        let aliceReady = WardrobeReady(scope: "alice", body: body, cache: reopened)
        let offline = await aliceReady.figure(pose, using: fixture.art)
        XCTAssertNotNil(offline)
        XCTAssertTrue(aliceReady.matches(scope: "alice", body: body))
        XCTAssertFalse(aliceReady.matches(scope: "bob", body: body))
        XCTAssertFalse(aliceReady.matches(scope: "alice", body: body.withoutClothing))

        let bob = try WardrobeCache(local: folder, player: "bob", root: fixture.cacheRoot)
        let bobReady = WardrobeReady(scope: "bob", body: body, cache: bob)
        let unprepared = await bobReady.figure(pose, using: fixture.art)
        XCTAssertNil(unprepared)

        let suite = "wardrobe-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        reopened.stopWrites()
        XCTAssertTrue(PlayerTraces(folder: fixture.cacheRoot, defaults: defaults).clear("alice"))
        do {
            try await reopened.prepare([pose], of: body) { _ in fixture.hat }
            XCTFail("A signed-out player's cache must stay closed")
        } catch WardrobeCache.Fault.retired {}
        let afterSignOut = await aliceReady.figure(pose, using: fixture.art)
        XCTAssertNil(afterSignOut)
    }

    @MainActor
    func testWardrobeRetriesTemporaryResponsesAndPublishesVerifiedRoadPoses() async throws {
        let paused = "TrainRunPaused", stride = "TrainRunStride"
        let fixture = try wardrobeFixture(paused, also: [stride])
        let body = OwnBody(levels: [:], worn: [.head: "leather_hood"])
        let origin = folder.appendingPathComponent("wardrobe-origin.txt")
        try "  https://wardrobe.invalid\n".write(to: origin, atomically: true, encoding: .utf8)
        let resources = WardrobeSession.Resources(local: folder, origin: origin, protocolClass: WardrobeRetryProtocol.self)

        for firstStatus in [503, 404] {
            WardrobeRetryProtocol.stub.withLock { $0 = .init(firstStatus: firstStatus, art: fixture.hat) }
            defer { WardrobeRetryProtocol.stub.withLock { $0 = nil } }
            let session = WardrobeSession(root: fixture.cacheRoot.appendingPathComponent(String(firstStatus)), resources: resources)
            let updates = WardrobeUpdates()
            await session.prepare(scope: "alice", body: body) { updates.ready.append($0) }
            let attempts = WardrobeRetryProtocol.stub.withLock { $0?.attempts }
            if firstStatus == 503 {
                XCTAssertEqual(attempts, 2)
                XCTAssertEqual(updates.ready.compactMap(\.poses), [Set([paused]), Set([paused, stride])])
                let first = try XCTUnwrap(updates.ready.first)
                XCTAssertFalse(first.includesAll([paused, stride]))
                let last = try XCTUnwrap(updates.ready.last)
                XCTAssertTrue(last.includesAll([paused, stride]))
                let dressed = await last.figure(paused, using: fixture.art)
                XCTAssertNotNil(dressed)
            } else {
                XCTAssertEqual(attempts, 1)
                XCTAssertTrue(updates.ready.isEmpty)
            }
        }
    }

    @MainActor private final class WardrobeUpdates {
        var ready = [WardrobeReady]()
    }

    private struct WardrobeFixture: Sendable {
        let art: OwnBodyArt
        let hat: Data
        let cacheRoot: URL
    }

    private func wardrobeFixture(_ pose: String, also otherPoses: [String] = []) throws -> WardrobeFixture {
        let local = folder.appendingPathComponent("own-body", isDirectory: true)
        try FileManager.default.createDirectory(at: local, withIntermediateDirectories: true)
        let poses = [pose] + otherPoses
        let layers: [BodyArtBook.Layer] = [
            .init(name: "body", skills: [.chest], stages: [1, 20]),
            .init(name: "hat", slot: .head, items: ["leather_hood"]),
        ]
        let book = BodyArtBook(pictures: Dictionary(uniqueKeysWithValues: poses.map { ($0, layers) }))
        let raw = try JSONEncoder().encode(book)
        try raw.write(to: local.appendingPathComponent("book.json"))
        let lean = try XCTUnwrap(UIImage(cgImage: paused(.green, height: 68)).pngData())
        let grown = try XCTUnwrap(UIImage(cgImage: paused(.red, height: 68)).pngData())
        let hat = try XCTUnwrap(UIImage(cgImage: paused(.blue, height: 10)).pngData())
        func digest(_ data: Data) -> String {
            CryptoKit.SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        }
        var files = [String: [String: Any]]()
        for pose in poses {
            let poseFolder = local.appendingPathComponent(pose, isDirectory: true)
            try FileManager.default.createDirectory(at: poseFolder, withIntermediateDirectories: true)
            try lean.write(to: poseFolder.appendingPathComponent("body-01.png"))
            try grown.write(to: poseFolder.appendingPathComponent("body-20.png"))
            files["\(pose)/body-01.png"] = ["bytes": lean.count, "sha256": digest(lean)]
            files["\(pose)/body-20.png"] = ["bytes": grown.count, "sha256": digest(grown)]
            files["\(pose)/hat-leather_hood.png"] = ["bytes": hat.count, "sha256": digest(hat), "item": "leather_hood"]
        }
        try JSONSerialization.data(withJSONObject: ["schema": 1, "bookSHA256": digest(raw), "files": files])
            .write(to: folder.appendingPathComponent("wardrobe.json"))
        return WardrobeFixture(art: OwnBodyArt(folder: local, baseOnly: true), hat: hat, cacheRoot: folder.appendingPathComponent("cache"))
    }

    #if DEBUG
    @MainActor
    func testRoadFinishKeepsTheAdmittedOutfitAndTheGhostResult() throws {
        let outfit = RookSample.season(["mixed"])
        let now = Date(timeIntervalSince1970: 1_798_394_400)
        for board in [TrainFixture.Board.padRunDone, .padRunSaved, .rideDone] {
            let source = RunProof(board, at: now, outfit: outfit)
            let run = try XCTUnwrap(source.reading(at: now)?.body)
            let result = try XCTUnwrap(run.rivalResult(at: now))
            let finish = RivalFinishScene(run: run, result: result).finish
            XCTAssertEqual(finish.rivalBody, outfit.rivalBody)
            XCTAssertEqual(finish.rival?.isStanding, true)
            XCTAssertEqual(try XCTUnwrap(finish.rival).gap > 0, result.youWon)
            XCTAssertEqual(run.raceResults(at: now).first?.ghost.runID, "before")
            XCTAssertNil(run.winningRowMeetingID)
        }
    }
    #endif

    func testRacingRivalHasHisOwnBuildAndNeverChangesOutfitWhenPaused() async throws {
        let body = OwnBody(levels: Dictionary(uniqueKeysWithValues: Skill.lifting.map { ($0, 99) }))
        for kit in [JourneyKit.running, .walking, .cycling, .rowing] {
            let rival = JourneyFigures.bundled(kit, of: body)
            let starter = JourneyFigures.bundled(kit, of: nil)
            let frame = try XCTUnwrap(rival.stride.drawings.first?.cgImage)
            let untrained = try XCTUnwrap(starter.stride.drawings.first?.cgImage)
            XCTAssertFalse(try pixels(frame) == pixels(untrained))
            let incomplete = await JourneyFigures.dressed(kit) { name in
                name == kit.figure.strip ? rival.stride : nil
            }
            if kit.figure.isOnFoot {
                XCTAssertNil(incomplete)
                let pause = try XCTUnwrap(rival.standing?.drawings.first?.cgImage)
                let initial = try XCTUnwrap(starter.standing?.drawings.first?.cgImage)
                XCTAssertFalse(try pixels(pause) == pixels(initial))
            } else {
                XCTAssertNotNil(incomplete)
            }
        }
    }

    func testEveryPoseKeepsDetailBeforeAndAfterReadingSkills() throws {
        let loaded = OwnBody(levels: [.chest: 99, .back: 99], worn: [.head: "plate_helm", .body: "plate_cuirass"])
        let book = try XCTUnwrap(OwnBodyArt.shipped.book)
        for (name, across) in BodyArtBook.drawings {
            let reference = try XCTUnwrap(UIImage(named: name)?.cgImage, name)
            let lights = name.hasPrefix("RestRoad") ? 9 : 1
            let scale = try XCTUnwrap(book.pixelScale(for: name), name)
            XCTAssertEqual(scale, 6, name)
            for actor: OwnBody? in [nil, loaded] {
                let art = OwnBodyArt.shipped.figure(name, of: actor)
                XCTAssertEqual(art.drawings.count, across * lights, name)
                XCTAssertEqual(art.margin, CGFloat(BodyArtBook.margin), name)
                for frame in art.drawings {
                    let image = try XCTUnwrap(frame.cgImage, name)
                    XCTAssertEqual(frame.scale, CGFloat(scale), name)
                    XCTAssertEqual(image.width, (reference.width / across + 2 * BodyArtBook.margin) * scale, name)
                    XCTAssertEqual(image.height, (reference.height / lights + BodyArtBook.margin) * scale, name)
                }
            }
        }
    }

    func testStandInIsShownForWhatIsNotThere() throws {
        let body = OwnBody(levels: [:]), name = "TrainRunStride"
        func margin(_ pictures: [String: [BodyArtBook.Layer]]) -> CGFloat { art(pictures).figure(name, of: body).margin }
        XCTAssertEqual(margin([:]), 0, "not drawn")
        XCTAssertEqual(margin([name: [.init(name: "body")]]), 0, "a file is missing")
        try write(paused(.red, height: 68), "\(name)/body.png")
        XCTAssertEqual(margin([name: [.init(name: "body")]]), 0, "one drawing where there should be twelve")
    }

    func testRiderKeepsTheFullImageInsideTheSameRoadBox() throws {
        let art = OwnBodyArt.shipped
        for body in [OwnBody(levels: [:]), OwnBody(levels: [.calves: 99, .chest: 99], worn: [.head: "plate_helm", .legs: "leather_leggings"])] {
            let ride = art.figure("TrainRideTurn", of: body)
            XCTAssertEqual(ride.drawings.count, 8)
            for frame in ride.drawings {
                XCTAssertEqual(frame.size, CGSize(width: 100, height: 72))
                let pixels = try XCTUnwrap(frame.cgImage)
                XCTAssertEqual([pixels.width, pixels.height], [600, 432])
            }
            XCTAssertEqual(ride.box(CGRect(x: 24, y: 24, width: 152, height: 120)), CGRect(x: 0, y: 0, width: 200, height: 144))
        }
    }

    func testFeetStandWhereTheStandInsDo() {
        let own = FigureArt(drawings: [sheetImage(CGSize(width: 96, height: 68)) {}], margin: 12)
        XCTAssertEqual(own.box(CGRect(x: 100, y: 200, width: 144, height: 112)), CGRect(x: 76, y: 176, width: 192, height: 136))
    }

    private func art(_ pictures: [String: [BodyArtBook.Layer]]) -> OwnBodyArt {
        try? JSONEncoder().encode(BodyArtBook(pictures: pictures)).write(to: folder.appendingPathComponent("book.json"))
        return OwnBodyArt(folder: folder)
    }

    private func paused(_ colour: UIColor, height: CGFloat) -> CGImage {
        sheet(CGSize(width: 96, height: 68)) {
            colour.setFill()
            UIRectFill(CGRect(x: 0, y: 0, width: 96, height: height))
        }
    }

    private func sheet(_ size: CGSize, _ draw: () -> Void) -> CGImage { sheetImage(size, draw).cgImage! }

    private func sheetImage(_ size: CGSize, _ draw: () -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in draw() }
    }

    private func write(_ image: CGImage, _ path: String) throws {
        let file = folder.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try XCTUnwrap(UIImage(cgImage: image).pngData()).write(to: file)
    }

    private func pixels(_ image: CGImage) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try XCTUnwrap(CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return bytes
    }
}

private final class WardrobeRetryProtocol: URLProtocol {
    struct Reply: Sendable {
        let firstStatus: Int
        let art: Data
        var attempts = 0
    }

    static let stub = OSAllocatedUnfairLock<Reply?>(initialState: nil)

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let client,
              let (status, art) = Self.stub.withLock({ reply -> (Int, Data)? in
                  guard var value = reply else { return nil }
                  value.attempts += 1
                  reply = value
                  return (value.attempts == 1 ? value.firstStatus : 200, value.art)
              }),
              let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if status == 200 { client.urlProtocol(self, didLoad: art) }
        client.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
