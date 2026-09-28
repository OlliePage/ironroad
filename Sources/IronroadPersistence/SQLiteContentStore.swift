import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// Publishes a content document as the next numbered `content_version` row
/// and swaps the shared `DiaryCatalogueSource` to it once that row has
/// committed — never before, so a reader can only ever see the previous
/// whole list or the new whole list, never a version number that has moved
/// ahead of the catalogue it names.
public struct SQLiteContentStore: ContentStore {
    private let database: IronroadDatabase
    private let source: DiaryCatalogueSource

    public init(database: IronroadDatabase, source: DiaryCatalogueSource) {
        self.database = database
        self.source = source
    }

    public func publish(_ document: ContentDocument, at date: Date) async throws -> ContentPublishReceipt {
        let problems = ContentChecker.problems(in: document)
        guard problems.isEmpty else { throw ContentStoreError.invalid(problems) }
        // `problems.isEmpty` already guarantees this succeeds; a second,
        // independent check inside `DiaryCatalogue.init` would only ever
        // repeat the same verdict.
        let catalogue = try DiaryCatalogue(document: document)

        let canonicalJSON = String(decoding: try APIJSONCoding.encode(document), as: UTF8.self)
        let sha256 = SHA256.hexDigest(Array(canonicalJSON.utf8))
        // The document currently served, not necessarily the latest stored
        // row: before the first publish there is no stored row at all, and
        // `added`/`changed`/`removed` still need something to diff against
        // (the built-in list, per the spec's *List changes*).
        let previousDocument = source.current.catalogue.document

        let outcome = try await database.writer.write { db -> (version: Int, stored: Bool) in
            if let latestRow = try Row.fetchOne(db, sql: """
                SELECT version, sha256 FROM content_version ORDER BY version DESC LIMIT 1
                """) {
                let latestVersion: Int = latestRow["version"]
                let latestSHA: String = latestRow["sha256"]
                guard latestSHA != sha256 else { return (latestVersion, false) }
                let newVersion = latestVersion + 1
                try db.execute(sql: """
                    INSERT INTO content_version (version, published_at, sha256, body_json) VALUES (?, ?, ?, ?)
                    """, arguments: [newVersion, date.timeIntervalSince1970, sha256, canonicalJSON])
                return (newVersion, true)
            }
            try db.execute(sql: """
                INSERT INTO content_version (version, published_at, sha256, body_json) VALUES (?, ?, ?, ?)
                """, arguments: [1, date.timeIntervalSince1970, sha256, canonicalJSON])
            return (1, true)
        }

        if outcome.stored {
            source.replace(with: DiaryCatalogueSource.Snapshot(version: outcome.version, catalogue: catalogue))
        }

        let diff = outcome.stored ? Self.diff(from: previousDocument, to: document)
            : (added: [String](), changed: [String](), removed: [String]())
        return ContentPublishReceipt(
            version: outcome.version, diaries: document.diaries.count, tasks: document.tasks.count,
            added: diff.added, changed: diff.changed, removed: diff.removed
        )
    }

    /// Task rows compared by id: present only in `next` is added, present in
    /// both but unequal is changed, present only in `previous` is removed.
    /// Order follows each document's own task order, not catalogue order —
    /// the order Ollie's spreadsheet already puts them in.
    private static func diff(from previous: ContentDocument, to next: ContentDocument)
        -> (added: [String], changed: [String], removed: [String]) {
        let previousByID = Dictionary(previous.tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let nextByID = Dictionary(next.tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let added = next.tasks.filter { previousByID[$0.id] == nil }.map(\.id)
        let removed = previous.tasks.filter { nextByID[$0.id] == nil }.map(\.id)
        let changed = next.tasks.filter { task in
            guard let old = previousByID[task.id] else { return false }
            return old != task
        }.map(\.id)
        return (added, changed, removed)
    }
}
