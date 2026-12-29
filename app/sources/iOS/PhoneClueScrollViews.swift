import IronroadCore
import SwiftUI

/// A clue scroll or its casket in a bag slot. The scroll reuses the Quests
/// scroll art and the casket reuses the workout log's, so no new art is drawn.
struct PhoneClueScrollArt: View {
    let entry: ClueScrollBag.Entry
    var fit: ItemArtwork.Fit = .contained

    var body: some View {
        switch entry.kind {
        case .scroll:
            if fit == .slot {
                ItemSlotArtwork(assetName: "NavQuests", interpolation: .none)
            } else {
                Image("NavQuests")
                    .resizable()
                    .interpolation(.none)
                    .scaledToFit()
            }
        case .casket:
            PhoneDropCasketIcon(isOpen: false)
        }
    }

    static func label(for entry: ClueScrollBag.Entry) -> String {
        switch entry.kind {
        case .scroll:
            let progress = ClueScrollBag.progress(of: entry.scroll)
            return "Clue scroll, \(progress.count) of \(progress.target)"
        case .casket:
            return "Clue casket, ready to open"
        }
    }
}

/// A clue scroll laid open over the bag (Ollie, 2026-09-14): the clue in the
/// game face, its countable progress, and when it is judged. It is read, not
/// operated, so there is no button on it; tapping anywhere closes it.
struct PhoneClueScrollParchment: View {
    let scroll: ClueScrollPayload
    let close: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()

            PhoneClueScrollWords(scroll: scroll)
                .padding(.horizontal, 26)
                .padding(.vertical, 24)
                .frame(maxWidth: 420, alignment: .leading)
                .background { LevelUpParchment() }
                .padding(20)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: close)
        .accessibilityIdentifier("phone.inventory.clue-scroll")
    }
}

/// What the parchment says. With `fills`, it is a page of its own: larger,
/// and spread down the height it is given.
struct PhoneClueScrollWords: View {
    let scroll: ClueScrollPayload
    var fills = false

    private var progress: ClueScrollBag.Progress { ClueScrollBag.progress(of: scroll) }

    var body: some View {
        VStack(alignment: .leading, spacing: fills ? 18 : 12) {
            Text("Clue scroll")
                .font(IronroadStyle.gameFont(size: fills ? 22 : 21))
                .foregroundStyle(LevelUpNotice.blue)

            Text(scroll.conditionText)
                .font(IronroadStyle.gameFont(size: fills ? 30 : 22))
                .foregroundStyle(LevelUpNotice.ink)
                .fixedSize(horizontal: false, vertical: true)

            // `untrained_skills` names a count of these, not one skill.
            if let skills = scroll.skills, !skills.isEmpty {
                IronroadStyle.wordsText(skills.joined(separator: ", "), size: fills ? 18 : 16)
                    .font(IronroadStyle.gameFont(size: fills ? 18 : 16))
                    .foregroundStyle(LevelUpNotice.ink.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if fills { Spacer(minLength: 0) }
            VStack(alignment: .leading, spacing: fills ? 10 : 6) {
                Text("\(progress.count) of \(progress.target)")
                    .font(IronroadStyle.gameFont(size: fills ? 22 : 20))
                    .foregroundStyle(LevelUpNotice.ink)
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(LevelUpNotice.ink.opacity(0.18))
                        Rectangle().fill(LevelUpNotice.blue)
                            .frame(width: proxy.size.width * progress.fraction)
                    }
                }
                .frame(height: 8)
            }

            if fills { Spacer(minLength: 0) }
            Text("Judged on your next qualifying session.")
                .font(IronroadStyle.gameFont(size: fills ? 18 : 16))
                .foregroundStyle(LevelUpNotice.ink.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
