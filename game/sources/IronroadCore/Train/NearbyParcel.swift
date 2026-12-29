// The server has no CryptoKit, and never sees one of these.
#if canImport(CryptoKit)
import CryptoKit
import Foundation

/// A message between a player's own iPhone and iPad. It is sealed whole with the
/// key only those two hold, and then cut to what Bluetooth carries at once.
///
/// What stands outside the seal is a number drawn for this message, which piece
/// this is, and of how many. The length says nothing either: it goes up in
/// steps, or 99 beats could be told from 100.
public enum NearbyParcel {
    public enum Fault: Error { case tooLong, noRoom }

    public static let longestMessage = 1_024
    /// A parcel opens within a minute of being sealed, so one taken from the air
    /// and played back later is nothing.
    static let life: TimeInterval = 60

    static let step = 256
    /// The number in four bytes, the piece and how many in one each.
    static let head = 6
    /// Inside the seal, before the message: when it was sealed, and its length.
    static let inside = 10

    /// `limit` is the most one piece may be, its head included.
    public static func pieces(_ message: Data, key: SymmetricKey, limit: Int, now: Date = Date()) throws -> [Data] {
        guard message.count <= longestMessage else { throw Fault.tooLong }
        guard limit > head else { throw Fault.noRoom }
        var plain = Data(bytes(now.timeIntervalSince1970.bitPattern))
        plain.append(contentsOf: bytes(UInt16(message.count)))
        plain.append(message)
        plain.append(Data(count: (step - plain.count % step) % step))
        let sealed = try ChaChaPoly.seal(plain, using: key).combined
        let room = limit - head, count = (sealed.count + room - 1) / room
        guard count <= Int(UInt8.max) else { throw Fault.noRoom }
        let number = bytes(UInt32.random(in: .min ... .max))
        return (0..<count).map { index in
            var piece = Data(number)
            piece.append(contentsOf: [UInt8(index), UInt8(count)])
            piece.append(sealed.dropFirst(index * room).prefix(room))
            return piece
        }
    }

    /// Puts pieces together again, in whatever order they come.
    public struct Joiner: Sendable {
        /// This many messages may be part way at once, and then the oldest is given up.
        static let most = 3

        private struct Waiting: Sendable {
            let number: Data
            let count: Int
            var pieces: [Int: Data] = [:]
        }

        private let key: SymmetricKey
        private var waiting: [Waiting] = []

        public init(key: SymmetricKey) { self.key = key }

        /// The message, with its last piece. Nil while it is not whole, and for
        /// one that is not ours.
        public mutating func take(_ piece: Data, now: Date = Date()) -> Data? {
            let piece = Data(piece)
            guard piece.count > NearbyParcel.head else { return nil }
            let number = Data(piece.prefix(4)), index = Int(piece[4]), count = Int(piece[5])
            guard index < count else { return nil }
            var message = waiting.first { $0.number == number && $0.count == count } ?? Waiting(number: number, count: count)
            waiting.removeAll { $0.number == number }
            message.pieces[index] = Data(piece.dropFirst(NearbyParcel.head))
            // Nobody else can fill this device's memory: more than a message can be is dropped.
            guard message.pieces.values.map(\.count).reduce(0, +) <= NearbyParcel.longestSealed else { return nil }
            guard message.pieces.count == count else {
                waiting = (waiting + [message]).suffix(Self.most)
                return nil
            }
            var sealed = Data()
            for index in 0..<count { sealed.append(message.pieces[index] ?? Data()) }
            return NearbyParcel.open(sealed, key: key, now: now)
        }
    }

    /// The longest message in its last step, with the nonce and the tag.
    private static let longestSealed = (longestMessage + inside + step - 1) / step * step + 28

    private static func open(_ sealed: Data, key: SymmetricKey, now: Date) -> Data? {
        guard let box = try? ChaChaPoly.SealedBox(combined: sealed), let opened = try? ChaChaPoly.open(box, using: key) else { return nil }
        let plain = Data(opened)
        guard plain.count >= inside else { return nil }
        let instant: UInt64 = plain.prefix(8).reduce(0) { ($0 << 8) | UInt64($1) }
        let sealedAt = Date(timeIntervalSince1970: Double(bitPattern: instant)), count = Int(plain[8]) << 8 | Int(plain[9])
        guard abs(now.timeIntervalSince(sealedAt)) <= life, plain.count >= inside + count else { return nil }
        return Data(plain.dropFirst(inside).prefix(count))
    }

    private static func bytes(_ value: some FixedWidthInteger) -> [UInt8] { withUnsafeBytes(of: value.bigEndian) { Array($0) } }
}
#endif
