import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@Suite("Phone Energy lifecycle")
@MainActor
struct PhoneEnergyLifecycleTests {
    @Test("A cancelled task cannot create an Energy ledger")
    func cancelledWorkCannotStartEnergy() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = RecoveryEnergyStore(settings: .preview(),
            persistence: RecoveryEnergyPersistence(rootOverride: directory))
        let gate = ControlledWorkoutRead(())
        await gate.holdNext()
        let work = Task {
            _ = try? await gate.read()
            await store.start()
        }
        try await gate.waitForCalls(1)
        work.cancel()
        await gate.release(1)
        await work.value
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test("A retired Energy store cannot resume when its refresh policy permits work again")
    func retiredEnergyInstanceCannotRevive() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        var permitsRefresh = false
        let store = RecoveryEnergyStore(settings: .preview(),
            persistence: RecoveryEnergyPersistence(rootOverride: directory),
            permitsRefresh: { permitsRefresh })
        await store.start()
        await store.refresh()
        #expect(!FileManager.default.fileExists(atPath: directory.path))
        store.suspend()
        permitsRefresh = true
        await store.start()
        await store.refresh()
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test("A permitted Energy store initializes its own ledger")
    func permittedStoreInitializesEnergy() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = RecoveryEnergyStore(settings: .preview(),
            persistence: RecoveryEnergyPersistence(rootOverride: directory), permitsRefresh: { true })
        await store.start()
        #expect(FileManager.default.fileExists(atPath: directory.path))
    }
}
