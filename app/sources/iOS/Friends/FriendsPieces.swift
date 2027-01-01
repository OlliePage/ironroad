import IronroadCore
import SwiftUI
import UIKit

// What the list of everybody who plays is made of, on iPhone and iPad alike.

struct FriendsHeading: View {
    let words: String
    var size: CGFloat = 22

    init(_ words: String, size: CGFloat = 22) {
        self.words = words
        self.size = size
    }

    var body: some View {
        FriendsLine(text: words, sizes: [size, size * 0.8, size * 0.65, size * 0.5])
            .foregroundStyle(IronroadStyle.figure)
            .frame(maxWidth: .infinity, minHeight: 32)
    }
}

/// One line, at the largest of `sizes` that fits. Shrinking it by a scale
/// factor would leave a drawn comma as tall as it was.
private struct FriendsLine: View {
    let text: String
    let sizes: [CGFloat]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(sizes, id: \.self) { size in IronroadStyle.wordsText(text, size: size).lineLimit(1) }
        }
    }
}

/// A common frame for a place in the ranking and the wearer's full portrait.
struct FriendFrame: ViewModifier {
    let player: FriendsPresentation.Row

    func body(content: Content) -> some View {
        let stroke = Color(hex: player.isRival ? 0x906380 : player.isYou ? 0x93724B : 0x6A7854)
        let glow = Color(hex: player.isRival ? 0x84526A : player.isYou ? 0x855E2E : 0x55634A)
        let dark = Color(hex: player.isRival ? 0x211A21 : player.isYou ? 0x19160F : 0x171E18)
        let shape = RoundedRectangle(cornerRadius: 7)
        content
            .background {
                shape.fill(dark)
                shape.fill(RadialGradient(colors: [glow.opacity(0.74), .clear],
                                          center: UnitPoint(x: 0.27, y: 0.56), startRadius: 2, endRadius: 154))
            }
            .overlay { shape.strokeBorder(stroke) }
            .overlay { shape.inset(by: 3).strokeBorder(IronroadStyle.cream.opacity(0.12)) }
    }
}

struct FriendNameLine: View {
    let row: FriendsPresentation.Row
    let failed: Bool
    var size: CGFloat = 26

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            FriendsLine(text: row.name, sizes: [size, 22, 18, 15, 13])
                .foregroundStyle(Color(hex: row.isRival ? 0xE7B5FC : row.isYou ? 0xDCBC7D : 0xBAD4BD))
            if row.isRival {
                Text("Your rival").foregroundStyle(Color(hex: 0xE3C6F5))
            } else if failed {
                Text("Gear unavailable").foregroundStyle(IronroadStyle.muted)
            } else if row.equipped == nil && !row.isYou {
                Text("Gear private").foregroundStyle(IronroadStyle.muted)
            }
        }
        .font(IronroadStyle.gameFont(size: 17))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct FriendsRow: View {
    let row: FriendsPresentation.Row
    var opens = false
    var height: CGFloat = 145
    var failed = false

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 4) {
                IronroadStyle.numberText("\(row.place)", size: 22)
                    .foregroundStyle(IronroadStyle.cream)
                    .frame(width: 30, height: 34)
                    .background(Color.black.opacity(0.42), in: RoundedRectangle(cornerRadius: 3))
                EquippedPortrait(traveller: row.figure, rival: row.isRival)
                    .frame(width: min(proxy.size.width * 0.28, height * 0.69), height: height - 10)
                FriendNameLine(row: row, failed: failed)
                IronroadStyle.numberText("\(row.levels.totalLevel)", size: 26)
                    .foregroundStyle(IronroadStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                    .fixedSize()
                if opens { PhoneLinkChevron().foregroundStyle(IronroadStyle.muted) }
            }
            .padding(.horizontal, 10)
            .frame(width: proxy.size.width, height: height)
        }
        .frame(height: height)
        .modifier(FriendFrame(player: row))
        .contentShape(Rectangle())
    }
}

/// Another player's fifteen skills. They have no progress on them: how far into
/// a level somebody is changes with every workout, and would say when they trained.
struct FriendLevelsGrid: View {
    let levels: FriendLevels
    let columns: Int
    var name: CGFloat = 16
    var level: CGFloat = 28
    var tallest: CGFloat = 130

    var body: some View {
        GeometryReader { proxy in
            let count = Self.columnsThatFit(width: proxy.size.width, name: name, level: level, maximum: columns)
            let tiles = FriendsPresentation.tiles(levels, across: count)
            let rows = CGFloat((tiles.count + count - 1) / count)
            let available = ((proxy.size.height - 2 - (rows - 1) * 6) / rows).rounded(.down)
            let height = max(Self.minimumHeight(name: name, level: level), min(tallest, available))
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: count), spacing: 6) {
                    ForEach(tiles, id: \.skill) { tile($0, height: height) }
                }
                .padding(1)
            }
            .contentMargins(.bottom, 0, for: .scrollContent)
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    static func columnsThatFit(width: CGFloat, name: CGFloat, level: CGFloat, maximum: Int) -> Int {
        func measure(_ text: String, at size: CGFloat) -> CGFloat {
            guard let face = IronroadStyle.runeScapeFontName, let font = UIFont(name: face, size: size) else {
                return CGFloat(text.count) * size * 0.65
            }
            return (text as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
        }
        let longest = Skill.allCases.map { measure($0.displayName, at: name) }.max() ?? 0
        let minimum = max(longest, 30 + 6 + measure("99", at: level)) + 12
        return max(1, min(maximum, Int((width - 2 + 6) / (minimum + 6))))
    }

    static func minimumHeight(name: CGFloat, level: CGFloat) -> CGFloat {
        func line(_ size: CGFloat) -> CGFloat {
            guard let face = IronroadStyle.runeScapeFontName, let font = UIFont(name: face, size: size) else {
                return (size * 1.35).rounded(.up)
            }
            return font.lineHeight.rounded(.up)
        }
        // The icon sets the second row's minimum height even on a small phone.
        return line(name) + 2 + max(30, line(level)) + 8
    }

    private func tile(_ tile: FriendsPresentation.Tile, height: CGFloat) -> some View {
        VStack(spacing: 2) {
            Text(tile.skill.displayName)
                .font(IronroadStyle.gameFont(size: name))
                .foregroundStyle(IronroadStyle.cream)
                .lineLimit(1).minimumScaleFactor(0.72)
            HStack(spacing: 6) {
                SkillIcon(skill: tile.skill)
                    .frame(width: 30, height: 30)
                    .clipped()
                IronroadStyle.numberText("\(tile.level)", size: level)
                    .foregroundStyle(IronroadStyle.figure)
                    .lineLimit(1)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
            }
        }
        .padding(.horizontal, 5)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
        .modifier(PhonePanelCell())
    }
}

/// Under a grid, as the player's own total is under theirs.
struct FriendsTotalLine: View {
    let total: Int
    var size: CGFloat = 16
    var height: CGFloat = 24

    var body: some View {
        IronroadStyle.numberText(FriendsCopy.totalLevel(total), size: size)
            .foregroundStyle(IronroadStyle.figure)
            .frame(maxWidth: .infinity).frame(height: height)
            .background(Color.black.opacity(0.24))
            .overlay(alignment: .top) { Rectangle().fill(IronroadStyle.muted.opacity(0.45)).frame(height: 1) }
    }
}

/// Who went past the player since they last opened the list, and the place that
/// cost them, over that list.
struct FriendsPassedLine: View {
    let store: FriendsStore

    var body: some View {
        if let words = FriendsCopy.passed(store.passed) {
            line(words, IronroadStyle.cream).accessibilityIdentifier("phone.friends.passed")
        }
        if let fall = store.fall {
            let rank = FriendsCopy.fell(to: fall.place, from: fall.was)
            let mixed = store.friends?.rows.contains(where: \.isRival) == true
            line(mixed ? "\(rank) among players" : rank, IronroadStyle.lagging).accessibilityIdentifier("phone.friends.fell")
        }
    }

    private func line(_ words: String, _ colour: Color) -> some View {
        IronroadStyle.wordsText(words, size: 18)
            .foregroundStyle(colour)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Why the list is the last one that was read, over that list.
struct FriendsProblemLine: View {
    let problem: FriendsProblem?

    var body: some View {
        if let problem {
            IronroadStyle.wordsText(FriendsCopy.old(problem), size: 16)
                .foregroundStyle(IronroadStyle.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("phone.friends.problem")
        }
    }
}

/// Before there is any list: it is on its way, or why it did not come.
struct FriendsWaiting: View {
    let store: FriendsStore

    var body: some View {
        VStack(spacing: 18) {
            if let problem = store.problem {
                IronroadStyle.wordsText(FriendsCopy.problem(problem), size: 20)
                    .foregroundStyle(IronroadStyle.cream)
                    .multilineTextAlignment(.center)
                Button(FriendsCopy.tryAgain) { Task { await store.refresh() } }
                    .buttonStyle(TrainQuietButtonStyle(width: 180, height: 50, text: 21))
                    .accessibilityIdentifier("phone.friends.try-again")
            } else {
                ProgressView().tint(IronroadStyle.cream)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// What the player goes by: asked for over the list and changed in Settings.
struct FriendNameForm: View {
    let store: FriendsStore
    /// Nil in Settings, where nothing was asked.
    var putOff: (() -> Void)?

    /// Nil until the player types, so the name they have, or the one suggested
    /// to them, is in the box as soon as it is read.
    @State private var typed: String?
    @State private var isSaving = false
    @State private var isSaved = false
    @State private var problem: FriendsProblem?
    @FocusState private var isTyping: Bool

    private var words: String { typed ?? store.friends?.name ?? store.friends?.suggestedName ?? "" }
    private var canSave: Bool { !isSaving && FriendName.kept(words).map { $0 != store.friends?.name } ?? false }

    var body: some View {
        VStack(spacing: 14) {
            IronroadStyle.wordsText(FriendsCopy.whoSees, size: 19)
                .foregroundStyle(IronroadStyle.muted)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
            field
            if let problem {
                IronroadStyle.wordsText(FriendsCopy.problem(problem), size: 19)
                    .foregroundStyle(IronroadStyle.decayText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("friends.name.problem")
            }
            Button(isSaved ? FriendsCopy.saved : FriendsCopy.save, action: save)
                .buttonStyle(TrainStartButtonStyle(height: 50, text: 21))
                .disabled(!canSave)
                .opacity(canSave ? 1 : 0.5)
                .accessibilityIdentifier("friends.name.save")
            if let putOff {
                Button(FriendsCopy.notNow, action: putOff)
                    .buttonStyle(TrainQuietButtonStyle(height: 44, text: 20))
                    .accessibilityIdentifier("friends.name.not-now")
            } else {
                OutfitChoice(store: store)
                RivalSettingsPanel(store: store)
                    .id(store.scope)
                    .task { await store.refreshRival() }
            }
        }
        .task { if store.friends == nil { await store.refresh() } }
    }

    private var field: some View {
        TextField("", text: Binding(get: { words }, set: { new in
            guard new != words else { return }
            typed = new
            problem = nil
            isSaved = false
        }), prompt: Text(FriendsCopy.yourName).foregroundStyle(IronroadStyle.muted))
            .font(IronroadStyle.gameFont(size: 26))
            .foregroundStyle(IronroadStyle.cream)
            .tint(IronroadStyle.figure)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .focused($isTyping)
            .onSubmit(save)
            .padding(.horizontal, 16)
            .frame(height: 64)
            .background {
                let shape = RoundedRectangle(cornerRadius: 10)
                shape.fill(TrainPalette.nameBox).overlay { shape.strokeBorder(TrainPalette.quietEdge) }
            }
            .contentShape(Rectangle())
            .onTapGesture { isTyping = true }
            .accessibilityIdentifier("friends.name.field")
    }

    private func save() {
        guard canSave else { return }
        isTyping = false
        isSaving = true
        problem = nil
        Task {
            problem = await store.setName(words)
            isSaving = false
            if problem == nil {
                typed = nil
                isSaved = true
            }
        }
    }
}
