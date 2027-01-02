import IronroadCore
import SwiftUI

/// Native materials and typography from the approved Watch master, revision 02.
enum WatchMasterStyle {
    static let background = Color.black
    static let gold = Color(red: 0.875, green: 0.753, blue: 0.475)
    static let cream = Color(red: 0.914, green: 0.894, blue: 0.820)
    static let muted = Color(red: 0.659, green: 0.667, blue: 0.569)
    static let bronze = Color(red: 0.376, green: 0.325, blue: 0.204)
    static let panel = Color(red: 0.102, green: 0.114, blue: 0.075)
    static let raised = Color(red: 0.204, green: 0.200, blue: 0.141)
}

struct WatchMasterIcon: View {
    let name: String
    var size: CGFloat = 26
    var body: some View {
        Image(ironroad: name).resizable().renderingMode(.original)
            .interpolation(.none).scaledToFit()
            .frame(width: size, height: size)
            .blendMode(name == "WatchHitPoints" ? .screen : .normal)
    }
}

struct WatchMasterPanel<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 6) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(9)
            .background(RoundedRectangle(cornerRadius: 7).fill(
                LinearGradient(colors: [WatchMasterStyle.raised, WatchMasterStyle.panel],
                               startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(WatchMasterStyle.bronze, lineWidth: 0.8))
            .foregroundStyle(WatchMasterStyle.cream)
    }
}

extension EnvironmentValues {
    /// Scrolls the page this view is on, to something that appears where nobody is looking.
    @Entry var watchPage: ScrollViewProxy?
}

struct WatchMasterScreen<Content: View>: View {
    let title: String
    var bottomInset: CGFloat = 0
    @ViewBuilder var content: Content
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    content
                    Color.clear.frame(height: 1).id("watch.master.bottom")
                }
                .environment(\.watchPage, proxy)
                .padding(.horizontal, 4).padding(.bottom, 12 + bottomInset)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            #if DEBUG
            .task {
                if WatchNotificationRetryProof.isRequested {
                    proxy.scrollTo("watch.settings.notifications", anchor: .center)
                } else if WatchMasterProof.screen != nil && ProcessInfo.processInfo.arguments.contains("--watch-proof-bottom") {
                    try? await Task.sleep(for: .milliseconds(350))
                    proxy.scrollTo("watch.master.bottom", anchor: .bottom)
                }
            }
            #endif
        }
        .background(WatchMasterStyle.background)
        .containerBackground(WatchMasterStyle.background, for: .navigation)
        .navigationTitle(title)
        .toolbar(.visible, for: .navigationBar)
        .tint(WatchMasterStyle.gold)
        .font(.footnote)
    }
}

struct WatchMasterRow: View {
    let icon: String
    let title: String
    var value: String = ""
    var body: some View {
        WatchMasterPanel {
            HStack(spacing: 7) {
                WatchMasterIcon(name: icon)
                Text(title).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if !value.isEmpty { Text(value).foregroundStyle(WatchMasterStyle.gold) }
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(WatchMasterStyle.muted)
            }.frame(minHeight: 27)
        }
    }
}

struct WatchMasterProgress: View {
    let fraction: Double
    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(red: 0.23, green: 0.25, blue: 0.18))
                Capsule().fill(LinearGradient(colors: [Color(red: 0.58, green: 0.46, blue: 0.18),
                    WatchMasterStyle.gold], startPoint: .leading, endPoint: .trailing))
                    .frame(width: proxy.size.width * max(0, min(1, fraction.isFinite ? fraction : 0)))
            }
        }.frame(height: 5)
    }
}

/// Resolve both images and slot facts from the same validated equipment value.
/// A pending equipment read cannot be mistaken for an empty slot.
enum WatchCharacterArtwork: String, Equatable {
    case unarmed = "WatchCharacterUnarmed"
    case ironbound = "WatchCharacterIronbound"

    /// The bag can supersede a stale Barbell read. Home uses the accepted
    /// outfit and Equipment supplies the same slots shown on its rails.
    func outfit(_ bag: [WornSlot: ItemID]) -> [WornSlot: ItemID] {
        var outfit = bag
        if self == .ironbound, outfit[.weapon] == nil, outfit[.shield] == nil {
            outfit[.weapon] = ItemID(rawValue: EquipmentItemID.ironboundBarbell.rawValue)
        }
        return outfit
    }

    static func resolve(_ state: EquipmentStatePayload?) -> Self? {
        guard let state else { return nil }
        if state.equippedItemIDs.isEmpty { return .unarmed }
        if state.equippedItemIDs == [.ironboundBarbell] { return .ironbound }
        return nil
    }
}

struct WatchCharacterPortrait: View {
    @Environment(\.ownBody) private var traveller
    let artwork: WatchCharacterArtwork?
    var worn: [WornSlot: ItemID]?
    var height: CGFloat = 170
    var body: some View {
        Group {
            if let artwork, let traveller {
                EquippedPortrait(traveller: traveller, worn: artwork.outfit(worn ?? traveller.worn))
            } else {
                VStack(spacing: 5) {
                    WatchMasterIcon(name: "NavEquipment", size: 30)
                    Text("Appearance unavailable").font(.caption2)
                        .foregroundStyle(WatchMasterStyle.muted)
                }
            }
        }.frame(maxWidth: .infinity).frame(height: height)
    }
}
