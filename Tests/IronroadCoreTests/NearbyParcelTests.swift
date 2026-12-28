#if canImport(CryptoKit)
import CryptoKit
import Foundation
import Testing

@testable import IronroadCore

/// What an iPhone and an iPad say to each other over Bluetooth, in a room where
/// anybody may listen.
@Suite("A parcel between a player's own devices")
struct NearbyParcelTests {
    private static let now = Date(timeIntervalSince1970: 1_798_480_800)
    private let key = SymmetricKey(size: .bits256)

    private func pieces(_ message: Data, limit: Int = 180) throws -> [Data] {
        try NearbyParcel.pieces(message, key: key, limit: limit, now: Self.now)
    }

    /// Everything a joiner makes of these pieces, a moment after they were sealed.
    private func joined(_ pieces: [Data], by joiner: inout NearbyParcel.Joiner, after seconds: Double = 1) -> [Data] {
        var whole: [Data] = []
        for piece in pieces {
            if let message = joiner.take(piece, now: Self.now + seconds) { whole.append(message) }
        }
        return whole
    }

    @Test("The longest message joins again from small pieces, in order and out of it", arguments: [180, 20])
    func joinsAgain(limit: Int) throws {
        let message = Data((0..<1_024).map { UInt8($0 % 251) })
        let sent = try pieces(message, limit: limit)
        #expect(sent.count > 1 && sent.allSatisfy { $0.count <= limit })
        for order in [sent, sent.reversed(), sent.shuffled()] {
            var joiner = NearbyParcel.Joiner(key: key)
            let whole = joined(order, by: &joiner)
            #expect(whole == [message])
        }
    }

    @Test("With a piece lost there is nothing, and the next message still joins")
    func pieceLost() throws {
        var joiner = NearbyParcel.Joiner(key: key), whole: [Data] = []
        let next = Data("the next".utf8)
        // Many that never finish are given up, and take no room.
        for _ in 0..<50 { whole += joined(Array(try pieces(Data(count: 900)).dropLast()), by: &joiner) }
        #expect(whole.isEmpty)
        whole += joined(try pieces(next), by: &joiner)
        #expect(whole == [next])
    }

    @Test("Another key reads nothing, and neither does this one once a byte has changed")
    func anotherKey() throws {
        let message = Data(#"{"beatsPerMinute":142}"#.utf8)
        let sent = try pieces(message, limit: 500)
        #expect(sent.allSatisfy { $0.range(of: Data("142".utf8)) == nil })
        var changed = try #require(sent.first)
        changed[changed.count - 20] ^= 1
        var stranger = NearbyParcel.Joiner(key: SymmetricKey(size: .bits256)), own = NearbyParcel.Joiner(key: key)
        let read = joined(sent, by: &stranger), broken = joined([changed], by: &own), whole = joined(sent, by: &own)
        #expect(read.isEmpty && broken.isEmpty && whole == [message])
    }

    @Test("The length does not tell 99 beats from 100")
    func lengthSaysNothing() throws {
        let fewer = try pieces(Data("99".utf8)), more = try pieces(Data("100".utf8))
        #expect(fewer.map(\.count) == more.map(\.count))
    }

    @Test("One recorded and played back later opens no more")
    func playedBack() throws {
        let sent = try pieces(Data("rest".utf8))
        var joiner = NearbyParcel.Joiner(key: key)
        let soon = joined(sent, by: &joiner, after: 59), late = joined(sent, by: &joiner, after: 61)
        #expect(soon.count == 1 && late.isEmpty)
    }

    @Test("What cannot be sent is refused, not cut short")
    func refused() {
        #expect(throws: NearbyParcel.Fault.self) { try pieces(Data(count: 1_025)) }
        #expect(throws: NearbyParcel.Fault.self) { try pieces(Data(count: 1_024), limit: 8) }
    }
}
#endif
