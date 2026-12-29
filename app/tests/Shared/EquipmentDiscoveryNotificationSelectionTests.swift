import Foundation
import IronroadCore
import Testing
@testable import Ironroad

/// D4 follow-up (Ollie, 25 Sep): "things inside the app ignore quiet hours."
/// During quiet hours the server holds the visible alert but sends a silent,
/// content-available push immediately, so the automatic equipment-find
/// reveal (`PhoneEquipmentDiscovery.swift`, `IronroadWatchApp.swift`) still
/// fires through this same shared selection class either way.
@MainActor
@Suite("Equipment discovery notification selection")
struct EquipmentDiscoveryNotificationSelectionTests {
    private static let eventID = "evt_0123456789abcdef0123456789abcdef"

    @Test("A silent, content-available equipment-found push reveals the find, exactly like an alert one")
    func silentPushRevealsFind() {
        let selection = EquipmentDiscoveryNotificationSelection()
        let userInfo: [AnyHashable: Any] = [
            "schema_version": 1,
            "event_id": Self.eventID,
            "route": "workout_outcome",
            "aps": ["category": "IRONROAD_EQUIPMENT_FOUND_V1", "content-available": 1]
        ]
        let handled = selection.receive(userInfo, categoryIdentifier: "IRONROAD_EQUIPMENT_FOUND_V1")

        #expect(handled)
        #expect(selection.findID == Self.eventID)
    }

    @Test("A malformed or non-equipment silent push never reveals a find")
    func silentPushOtherCategoryDoesNotReveal() {
        let selection = EquipmentDiscoveryNotificationSelection()
        let userInfo: [AnyHashable: Any] = [
            "schema_version": 1,
            "event_id": Self.eventID,
            "route": "workout_outcome",
            "aps": ["category": "IRONROAD_LEVEL_UP_V1", "content-available": 1]
        ]
        let handled = selection.receive(userInfo, categoryIdentifier: "IRONROAD_LEVEL_UP_V1")

        #expect(!handled)
        #expect(selection.findID == nil)
    }
}
