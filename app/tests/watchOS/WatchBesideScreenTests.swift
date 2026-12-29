import Foundation
import IronroadCore
import SwiftUI
import Testing
@testable import Ironroad

/// Which page a helping Watch shows. Its taps, its session and its silence are `WatchBesideSessionTests`'.
@MainActor
@Suite("The page of a Watch that helps the iPhone")
struct WatchBesideScreenTests {
    private static let six = Date(timeIntervalSince1970: 1_798_394_400)

    private func lift(id: String = "a", rest: Date? = nil, records: Int = 0) -> BesideState {
        BesideState(workoutID: id, kind: .lift, startedAt: Self.six, rest: rest.map { .init(startedAt: $0, endsAt: $0 + 150) }, next: "Bench Press", records: records)
    }

    @Test("Rest shows the road, Ready for two seconds at its end, and then the next set")
    func ready() {
        let face = WatchBesideFace(), state = lift(rest: Self.six), rest = state.rest
        #expect(face.page(state, now: Self.six + 149) == rest.map(WatchBesideFace.Page.rest))
        #expect(face.page(state, now: Self.six + 150) == .ready && face.page(state, now: Self.six + 151.9) == .ready)
        #expect(face.page(state, now: Self.six + 152) == .lift)
    }

    @Test("A row has its river from the moment it is asked for: unheard, paused, and helping an iPad. A run has the plain page")
    func river() {
        let face = WatchBesideFace()
        func state(_ kind: BesideState.Kind, paused: Date? = nil, race: BesideState.Race? = nil) -> BesideState {
            BesideState(workoutID: "a", kind: kind, startedAt: Self.six, pausedAt: paused, metres: 900, race: race)
        }
        #expect(face.page(nil, asked: .rowing, now: Self.six) == .river && face.page(nil, asked: .cycling, now: Self.six) == .river)
        #expect(face.page(nil, now: Self.six) == .lift)
        for row in [state(.row), state(.row, paused: Self.six), state(.ride, race: .init(metresPerSecond: 4))] { #expect(face.page(row, now: Self.six) == .river) }
        #expect(face.page(state(.run), now: Self.six) == .run)
    }

    @Test("A record has the page for three seconds, once, and one from before the Watch joined has none")
    func record() {
        let face = WatchBesideFace()
        face.follow(lift(records: 2), pulse: nil, now: Self.six)
        #expect(face.page(lift(records: 2), now: Self.six) == .lift)
        let beaten = lift(rest: Self.six + 10, records: 3)
        face.follow(beaten, pulse: nil, now: Self.six + 10)
        face.follow(beaten, pulse: nil, now: Self.six + 12)
        #expect(face.page(beaten, now: Self.six + 12.9) == .record)
        #expect(face.page(beaten, now: Self.six + 13) == beaten.rest.map(WatchBesideFace.Page.rest))
        // The next workout counts from its own beginning.
        face.follow(lift(id: "b", records: 5), pulse: nil, now: Self.six + 20)
        #expect(face.page(lift(id: "b", records: 5), now: Self.six + 20) == .lift)
    }

    @Test("The heart at rest is measured against the set that has just ended, from when that set began")
    func heartAtSet() {
        let face = WatchBesideFace()
        face.follow(lift(), pulse: 104, now: Self.six)
        // It climbs through the set, which began at 104.
        face.follow(lift(), pulse: 141, now: Self.six + 30)
        let first = lift(rest: Self.six + 40)
        face.follow(first, pulse: 145, now: Self.six + 40)
        #expect(face.pulseAtSet == 104)
        // The second set begins as its rest ends, at 118, whatever it was before.
        face.follow(first, pulse: 125, now: Self.six + 120)
        face.follow(first, pulse: 118, now: Self.six + 190)
        face.follow(first, pulse: 139, now: Self.six + 215)
        #expect(face.pulseAtSet == 104)
        face.follow(lift(rest: Self.six + 220), pulse: 139, now: Self.six + 220)
        #expect(face.pulseAtSet == 118)
    }

    @Test("Back shows the routines while it goes on helping, and TRAIN or another START brings it back")
    func putAway() async throws {
        let practice = WatchTrainPractice(), train = WatchBesideBoards.make(.set, practice)
        for _ in 0..<200 where train.beside?.state == nil { try await Task.sleep(for: .milliseconds(5)) }
        #expect(WatchTrainHost(train: train, leave: { _ in }).helper != nil)
        train.besideFace.putAway()
        #expect(WatchTrainHost(train: train, leave: { _ in }).helper == nil && train.beside?.isHelping == true)
        train.besideFace.opened()
        #expect(WatchTrainHost(train: train, leave: { _ in }).helper != nil)
    }

    /// As the pages have them, on the smallest Watch: 162 points wide.
    @Test("The longest name has two lines, whole, on the smallest Watch", arguments: ["Chest Supported Incline Row (Dumbbell)", "Overhead Press"])
    func longestName(name: String) throws {
        let scale = WatchBoardScale(size: CGSize(width: 162, height: 197)), room = CGSize(width: scale(168), height: scale(49))
        let fits = try WatchBesideNext.sizes.contains { size in
            let text = Text(name).font(IronroadStyle.gameFont(size: scale(size))).fixedSize(horizontal: false, vertical: true).frame(width: room.width)
            let image = try #require(ImageRenderer(content: text).cgImage)
            return CGFloat(image.height) <= room.height
        }
        #expect(fits)
    }
}
