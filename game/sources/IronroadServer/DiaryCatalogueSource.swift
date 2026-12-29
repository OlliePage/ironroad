import Foundation
import IronroadCore

/// The one `DiaryCatalogue` the running server judges and displays against
/// right now, and its published version number. `SQLiteStoreSet` builds one
/// at boot — the latest published `content_version` row, or the built-in
/// list — and threads the same instance into both `SQLiteDiaryStore` and
/// `SQLiteContentStore`, so a publish that swaps it (`replace(with:)`) is
/// seen by every diary request immediately, with no restart.
///
/// `current` always answers a whole `Snapshot`, never a version read apart
/// from its catalogue: a request that reads `current` once at its own start
/// sees either the list from before a concurrent publish or the list from
/// after it, in full, never a mixture of the two.
///
/// NSLock-protected, like `DisplayCopyRegistry`: `@unchecked Sendable`
/// because Swift's own isolation checking cannot see the lock that makes
/// this safe.
public final class DiaryCatalogueSource: @unchecked Sendable {
    public struct Snapshot: Sendable {
        public let version: Int
        public let catalogue: DiaryCatalogue

        public init(version: Int, catalogue: DiaryCatalogue) {
            self.version = version
            self.catalogue = catalogue
        }
    }

    private let lock = NSLock()
    private var snapshot: Snapshot

    public init(version: Int, catalogue: DiaryCatalogue) {
        self.snapshot = Snapshot(version: version, catalogue: catalogue)
    }

    /// One locked read: never a mixture of one snapshot's version with
    /// another's catalogue.
    public var current: Snapshot {
        lock.lock()
        defer { lock.unlock() }
        return snapshot
    }

    public func replace(with snapshot: Snapshot) {
        lock.lock()
        defer { lock.unlock() }
        self.snapshot = snapshot
    }
}
