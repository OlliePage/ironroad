#if DEBUG
import IronroadCore
import SwiftUI

/// The Body weight page holding a reading that the server refuses every time,
/// for the test that presses its two buttons. Memory only: nothing is sent or
/// saved.
struct PhoneBodyMassRefusedProof: View {
    static let launchArgument = "--ironroad-body-weight-refused-proof"
    static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains(launchArgument) }
    @StateObject private var fixture = PhoneBodyMassRefusedFixture()

    var body: some View {
        NavigationStack {
            if fixture.wasRefused {
                PhoneBodyMassScreen(store: fixture.store) { await fixture.store.refresh() }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Text("Sent: \(fixture.sent)")
                .accessibilityIdentifier("phone.body-mass.proof.sent")
        }
        .task { await fixture.recordOnce() }
    }
}

@MainActor
private final class PhoneBodyMassRefusedFixture: ObservableObject, BodyMassAPI, PhoneBodyMassIntentPersisting {
    @Published private(set) var sent = 0
    @Published private(set) var wasRefused = false
    private var kept: PreparedBodyMassReading?
    private let settings: ConnectionSettings = {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://refused-weight.invalid"
        settings.readKey = "refused-weight-read"
        settings.appWriteKey = "refused-weight-write"
        return settings
    }()
    private(set) lazy var store = PhoneBodyMassStore(
        settings: settings,
        cache: .bodyMass(rootURL: FileManager.default.temporaryDirectory
            .appendingPathComponent("RefusedWeight-" + UUID().uuidString, isDirectory: true)),
        persistence: self, clientProvider: { [weak self] in self })

    /// The page opens on a reading that was refused once. Opening it sends the
    /// reading a second time, as it does for a player.
    func recordOnce() async {
        store.setActive(true)
        await store.save(kilograms: 82.4, measuredAt: Date().addingTimeInterval(-60))
        wasRefused = true
    }

    func state() async throws -> BodyMassStatePayload {
        .init(asOf: Date(), averageKilograms: 82, latest: nil, source: .configured)
    }
    func record(_ reading: PreparedBodyMassReading) async throws -> BodyMassReceiptPayload {
        sent += 1
        throw BodyMassClientError.rejected
    }
    func load(scope: String) throws -> PreparedBodyMassReading? { kept }
    func save(_ reading: PreparedBodyMassReading, scope: String) throws { kept = reading }
    func remove(_ reading: PreparedBodyMassReading, scope: String) throws { kept = nil }
}
#endif
