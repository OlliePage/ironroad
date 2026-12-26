import SwiftUI

/// Plan your week on iPad. It covers Home while `PlanPlace.isOpen`.
struct PadPlanPage: View {
    @Bindable var store: XPForecastPhoneStore
    let initialDay: Date
    let close: () -> Void

    var body: some View {
        XPForecastPlanScreen(store: store, initialDay: initialDay)
    }
}
