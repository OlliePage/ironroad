import Foundation
import IronroadCore

/// Where a routine that is held can be put down: the folders, none, or a new one.
public enum ChooserShelf: Equatable, Hashable, Sendable {
    case folder(Int), none, new

    /// The end of its row's identifier.
    public var identifier: String {
        switch self {
        case .folder(let id): "\(id)"
        case .none: "none"
        case .new: "new"
        }
    }
}

/// The folders as they lie over the list while a routine is held. The list has
/// few points to give on an iPhone, so the rows are lower when there are many,
/// and move past the finger when there are more than that.
public struct ChooserShelfLayout: Equatable, Sendable {
    public static let gap: CGFloat = 8, tallest: CGFloat = 60, lowest: CGFloat = 44

    public let shelves: [ChooserShelf]
    /// The height of the list that they lie over.
    public let height: CGFloat

    /// `isLoose` for a routine in no folder already, which cannot leave one.
    public init(folderIDs: [Int], isLoose: Bool, height: CGFloat) {
        shelves = folderIDs.map(ChooserShelf.folder) + (isLoose ? [] : [.none]) + [.new]
        self.height = height
    }

    public var rowHeight: CGFloat {
        let count = CGFloat(shelves.count)
        return min(Self.tallest, max(Self.lowest, (height - Self.gap * (count - 1)) / count))
    }

    private var length: CGFloat { CGFloat(shelves.count) * (rowHeight + Self.gap) - Self.gap }

    /// How far they have moved up with the finger at `y`, from the list's top.
    /// All of them can be reached without going as far as either end of it.
    public func offset(at y: CGFloat) -> CGFloat {
        let over = length - height
        guard over > 0 else { return 0 }
        let edge = rowHeight, run = max(1, height - 2 * edge)
        return over * min(1, max(0, (y - edge) / run))
    }

    /// The one under the finger. Nil off the list, or between two.
    public func shelf(at y: CGFloat) -> ChooserShelf? {
        guard y >= 0, y <= height else { return nil }
        let place = y + offset(at: y), step = rowHeight + Self.gap, index = Int(place / step)
        guard shelves.indices.contains(index), place - CGFloat(index) * step <= rowHeight else { return nil }
        return shelves[index]
    }
}
