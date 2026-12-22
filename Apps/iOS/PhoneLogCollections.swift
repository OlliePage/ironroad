import IronroadCore
import SwiftUI

enum PhoneCollectionDetail {
    case item(ItemLogEntryPayload)
    case pet(PetCollection.Card)
}

/// STUB for the failing tests: an empty tab.
struct PhoneLogCollections: View {
    let itemLog: PhoneItemLogStore?
    let pets: PhonePetStore?
    let open: (PhoneCollectionDetail) -> Void

    var body: some View { EmptyView() }
}
