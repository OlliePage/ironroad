import Foundation
import Testing

/// A player's files, queues and Energy record are kept under one name. Every
/// sign-in changes the keys, so a name made from a key alone would make the app
/// look empty and leave unsent progress behind. `ConnectionSettings.accountScope`
/// has the player's tag to hand; nothing else in the apps may make a name.
@Suite("Player file name scan")
struct PlayerFileNameScanTests {
    @Test("Only ConnectionSettings names a player's files")
    func onlyConnectionSettingsNamesFiles() throws {
        var makers: Set<String> = []
        for file in try SwiftLiteralMask.swiftFiles(under: "app/sources")
        where SwiftLiteralMask.maskedLines(file.source).contains(where: { $0.contains("RecoveryEnergyScopeIdentity.make") }) {
            makers.insert(file.path)
        }
        #expect(makers == ["app/sources/Shared/ConnectionSettings.swift"])
    }
}
