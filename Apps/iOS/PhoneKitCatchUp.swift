import IronroadCore
import SwiftUI

/// Reads the bag and the gear again after each of the refresh coordinator's
/// passes, while Inventory or Equipment is open, and when Equipment opens. The
/// Watch opens boxes, rubs lamps and changes gear by itself
/// (`docs/superpowers/specs/2026-12-26-watch-first-release-design.md`), and these
/// pages used to read again only when something was done here.
///
/// It follows the pass and is not part of it: a slow or failed bag must neither
/// hold up the player's progress nor put off the next pass.
struct PhoneKitCatchUp: ViewModifier {
    let page: ShellDestination?
    let coordinator: PhoneWorkoutRefreshCoordinator
    let bag: PhoneBagStore
    let equipment: PhoneEquipmentViewModel
    let clueScrolls: PhoneClueScrollStore

    func body(content: Content) -> some View {
        content.onReceive(coordinator.cycleFinished) {
            guard page == .inventory || page == .wornEquipment else { return }
            readTheKit()
            // A clue's casket sits in Inventory, shut, until it is opened.
            if page == .inventory { Task { await clueScrolls.refresh() } }
        }
        // The next pass may be half a minute away. Inventory reads for itself.
        .onChange(of: page) { if page == .wornEquipment, coordinator.isActive { readTheKit() } }
    }

    private func readTheKit() {
        Task { await bag.refresh() }
        Task { await equipment.refresh() }
    }
}
