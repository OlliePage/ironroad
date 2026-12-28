import IronroadCore
import SwiftUI

/// The sizes the boards give TRAIN: `TrainHome` on iPhone, `PadTrainHome` on iPad.
struct TrainSizes {
    let cardPadding: EdgeInsets
    let title: CGFloat, facts: CGFloat, skill: CGFloat, skillGap: CGFloat
    let factsGap: CGFloat, picture: CGFloat, pictureInset: CGFloat, pictureCorner: CGFloat, pictureGaps: (top: CGFloat, bottom: CGFloat)
    let start: CGFloat, startText: CGFloat, lastTime: CGFloat, lastTimeGap: CGFloat
    let heading: CGFloat, headingGaps: (top: CGFloat, bottom: CGFloat)
    let tile: CGFloat, tileGap: CGFloat, tilePadding: CGFloat, tileIcon: CGFloat, level: CGFloat, levelXP: CGFloat, bar: CGFloat
    let barInset: (side: CGFloat, foot: CGFloat)
    let row: CGFloat, rowGap: CGFloat, rowPicture: CGFloat, rowFacts: CGFloat
    /// `words` is above and below a row's words, whose picture needs none.
    let rowInset: (leading: CGFloat, trailing: CGFloat, words: CGFloat), rowWordsGap: CGFloat

    // A board's inset starts inside its border. Here the border is drawn over
    // the inset, so each inset at a side holds the border as well.
    static let phone = TrainSizes(
        cardPadding: EdgeInsets(top: 14, leading: 17, bottom: 20, trailing: 17),
        title: 34, facts: 17, skill: 34, skillGap: 2, factsGap: 4,
        picture: 60, pictureInset: 3, pictureCorner: 6, pictureGaps: (11, 14),
        start: 62, startText: 28, lastTime: 17, lastTimeGap: 9,
        heading: 20, headingGaps: (12, 6),
        tile: 66, tileGap: 8, tilePadding: 10, tileIcon: 34, level: 25, levelXP: 14, bar: 5, barInset: (4, 3),
        row: 56, rowGap: 6, rowPicture: 48, rowFacts: 17,
        rowInset: (9, 13, 4), rowWordsGap: 1)

    static let pad = TrainSizes(
        cardPadding: EdgeInsets(top: 22, leading: 25, bottom: 20, trailing: 25),
        title: 46, facts: 22, skill: 56, skillGap: 6, factsGap: 4,
        picture: 118, pictureInset: 5, pictureCorner: 8, pictureGaps: (18, 20),
        start: 80, startText: 36, lastTime: 22, lastTimeGap: 14,
        heading: 26, headingGaps: (22, 12),
        tile: 104, tileGap: 12, tilePadding: 16, tileIcon: 62, level: 42, levelXP: 21, bar: 7, barInset: (5, 5),
        row: 84, rowGap: 8, rowPicture: 64, rowFacts: 17,
        rowInset: (9, 15, 12), rowWordsGap: 3)
}

/// The browns TRAIN is painted in, from the boards.
enum TrainPalette {
    static let card = Color(hex: 0x231D14)
    static let row = Color(hex: 0x1C1710)
    static let chosenRow = Color(hex: 0x33291C)
    static let edge = Color(hex: 0x4A3D2A)
    static let picture = Color(hex: 0x0A0906)
    static let quiet = Color(hex: 0x2A251A)
    static let quietEdge = Color(hex: 0x6D5A38)
    static let bar = Color(hex: 0x241D13)
}

/// An exercise as it is drawn everywhere in Train: its own picture, or the
/// plain weight when it has none.
struct TrainExerciseArt: View {
    let templateID: String?
    /// Close to a border or a name it is drawn a size down sooner than touch it.
    var staysInside = false

    var body: some View {
        if let name = ExercisePicture.assetName(templateID: templateID) {
            ExercisePictureImage(assetName: name, most: staysInside ? WholePixelImage.inside : 1.2)
        } else {
            WholePixelImage(assetName: "NavTrain", grid: 50, most: staysInside ? WholePixelImage.inside : 1.1)
        }
    }
}

/// START: the one filled button on its page.
struct TrainStartButtonStyle: ButtonStyle {
    let height: CGFloat
    let text: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        configuration.label
            .font(IronroadStyle.gameFont(size: text))
            .tracking(0.5)
            .foregroundStyle(IronroadStyle.figure)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
            .background {
                ZStack {
                    Color(hex: 0x77502B)
                    VStack(spacing: 0) {
                        Color(hex: 0xA57343).frame(height: 4)
                        Spacer(minLength: 0)
                        Color(hex: 0x4A3019).frame(height: 5)
                    }
                }
                .clipShape(shape)
                .shadow(color: .black.opacity(0.67), radius: 7, y: 4)
            }
            .overlay { shape.strokeBorder(IronroadStyle.figure, lineWidth: 2) }
            .offset(y: configuration.isPressed ? 2 : 0)
            .contentShape(shape)
    }
}

/// The routine that START begins, with its muscles, its exercises and what it
/// paid last time.
struct TrainRoutineBigCard: View {
    let card: TrainRoutineCard
    let sizes: TrainSizes
    let start: () -> Void
    /// A tap on the card, not on START, opens the routine's own page.
    var open: (() -> Void)?

    private var skills: [Skill] { card.skills.prefix(3).compactMap(Skill.init(rawValue:)) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: sizes.factsGap) {
                    IronroadStyle.wordsText(card.title, size: sizes.title)
                        .foregroundStyle(IronroadStyle.figure)
                        .accessibilityIdentifier("train.card.title")
                    IronroadStyle.wordsText(WorkoutLogCopy.size(sets: card.setCount, minutes: card.minutes), size: sizes.facts)
                        .foregroundStyle(IronroadStyle.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                HStack(spacing: sizes.skillGap) {
                    ForEach(skills, id: \.self) { SkillIcon(skill: $0).frame(width: sizes.skill, height: sizes.skill) }
                }
            }
            pictures
                .padding(.top, sizes.pictureGaps.top)
                .padding(.bottom, sizes.pictureGaps.bottom)
            Button(WorkoutLogCopy.start, action: start)
                .buttonStyle(TrainStartButtonStyle(height: sizes.start, text: sizes.startText))
                .accessibilityIdentifier("train.start")
            if let xp = card.lastXP {
                IronroadStyle.numberText(WorkoutLogCopy.lastTime(XPFormat.whole(xp)), size: sizes.lastTime)
                    .font(IronroadStyle.gameFont(size: sizes.lastTime))
                    .foregroundStyle(IronroadStyle.muted)
                    .padding(.top, sizes.lastTimeGap)
            }
        }
        .padding(sizes.cardPadding)
        .background {
            RoundedRectangle(cornerRadius: 8).fill(TrainPalette.card.opacity(0.93))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(TrainPalette.edge) }
        }
        .contentShape(Rectangle())
        .onTapGesture { open?() }
        .containerIdentifier("train.card")
    }

    /// The first five of its exercises, in the routine's order.
    private var pictures: some View {
        HStack(spacing: 0) {
            // Always five places, so that fewer pictures stand together at the left, not spread across the card.
            ForEach(0..<5, id: \.self) { index in
                if index > 0 { Spacer(minLength: 4) }
                let isShown = index < card.templateIDs.count
                TrainExerciseArt(templateID: isShown ? card.templateIDs[index] : nil, staysInside: true)
                    .padding(sizes.pictureInset)
                    // Smaller where five would not fit, as on an iPad held upright.
                    .frame(maxWidth: sizes.picture)
                    .aspectRatio(1, contentMode: .fit)
                    .background(TrainPalette.picture, in: RoundedRectangle(cornerRadius: sizes.pictureCorner))
                    .overlay { RoundedRectangle(cornerRadius: sizes.pictureCorner).strokeBorder(TrainPalette.edge) }
                    .opacity(isShown ? 1 : 0)
                    .layoutPriority(1)
            }
        }
    }
}

/// For a player with no routines: a workout with nothing in it, to add to.
struct EmptyWorkoutCard: View {
    let sizes: TrainSizes
    let start: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(WorkoutLogCopy.emptyWorkout)
                .font(IronroadStyle.gameFont(size: sizes.title))
                .foregroundStyle(IronroadStyle.figure)
            TrainExerciseArt(templateID: nil)
                .frame(width: 96, height: 96)
                .frame(maxWidth: .infinity, minHeight: 112)
            Button(WorkoutLogCopy.start, action: start)
                .buttonStyle(TrainStartButtonStyle(height: sizes.start, text: sizes.startText))
                .accessibilityIdentifier("train.start.empty")
        }
        .padding(sizes.cardPadding)
        .background {
            RoundedRectangle(cornerRadius: 8).fill(TrainPalette.card.opacity(0.93))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(TrainPalette.edge) }
        }
        .containerIdentifier("train.empty-workout")
    }
}

/// The levels the routine could bring today, two at the most.
struct TrainInReach: View {
    let levels: [XPForecastLevelUpPayload]
    let snapshots: [SkillSnapshot]
    let sizes: TrainSizes

    private struct Tile: Identifiable {
        let skill: Skill
        let level: Int
        let left: Int
        let progress: Double
        var id: Skill { skill }
    }

    /// The level comes from the server; how far off it is, from the skills the
    /// app already holds, so this card and Home never disagree.
    private var tiles: [Tile] {
        levels.prefix(2).compactMap { row in
            guard let skill = Skill(rawValue: row.skill), let now = snapshots.first(where: { $0.skill == skill }) else { return nil }
            let floor = Double(LevelCurve.xp(forLevel: now.level)), goal = Double(LevelCurve.xp(forLevel: row.to))
            guard goal > now.totalXP else { return nil }
            return Tile(skill: skill, level: row.to, left: Int((goal - now.totalXP).rounded(.up)),
                        progress: min(1, max(0, (now.totalXP - floor) / (goal - floor))))
        }
    }

    var body: some View {
        let tiles = tiles
        if !tiles.isEmpty {
            VStack(alignment: .leading, spacing: sizes.headingGaps.bottom) {
                Text(WorkoutLogCopy.inReach)
                    .font(IronroadStyle.gameFont(size: sizes.heading))
                    .foregroundStyle(IronroadStyle.cream)
                HStack(spacing: sizes.tileGap) {
                    ForEach(tiles) { tile($0).accessibilityIdentifier("train.in-reach.\($0.skill.rawValue)") }
                }
            }
            .padding(.top, sizes.headingGaps.top)
        }
    }

    private func tile(_ tile: Tile) -> some View {
        let shape = EquipmentChamferedRectangle(cornerCut: 7)
        return HStack(spacing: sizes.tilePadding - 2) {
            SkillIcon(skill: tile.skill).frame(width: sizes.tileIcon, height: sizes.tileIcon)
            // The two lines stand closer than the face's own line height.
            VStack(alignment: .leading, spacing: -2) {
                Text("\(tile.level)")
                    .font(IronroadStyle.gameFont(size: sizes.level))
                    .foregroundStyle(IronroadStyle.figure)
                    .shadow(color: .black, radius: 0, x: sizes.level > 30 ? 2 : 1, y: sizes.level > 30 ? 2 : 1)
                IronroadStyle.numberText("\(XPFormat.whole(tile.left)) XP", size: sizes.levelXP)
                    .font(IronroadStyle.gameFont(size: sizes.levelXP))
                    .foregroundStyle(Color(hex: 0xD8CFB4))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, sizes.tilePadding + 2)
        .padding(.bottom, sizes.bar + sizes.barInset.foot + 3)
        .frame(maxWidth: .infinity)
        .frame(height: sizes.tile)
        .background {
            shape.fill(LinearGradient(colors: [Color(hex: 0x565654), Color(hex: 0x434341)], startPoint: .top, endPoint: .bottom))
        }
        .overlay { shape.inset(by: 2).strokeBorder(Color(hex: 0x312F2D), lineWidth: 1) }
        .overlay { shape.strokeBorder(IronroadStyle.skillBevel, lineWidth: 2) }
        .overlay(alignment: .bottom) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Color(hex: 0x1D1D1B)
                    Color(hex: 0x4CE887).frame(width: proxy.size.width * tile.progress)
                }
            }
            .frame(height: sizes.bar)
            .padding(.horizontal, sizes.barInset.side + 2)
            .padding(.bottom, sizes.barInset.foot + 2)
        }
    }
}

/// TRAIN in one column: the routine to start, what it brings, and the others.
struct TrainScreen: View {
    let home: TrainHomePayload
    let chosen: TrainRoutineCard?
    let snapshots: [SkillSnapshot]
    let sizes: TrainSizes
    let start: (String) -> Void
    let choose: (String) -> Void
    let open: (String) -> Void
    /// Nil where there are routines, or no exercises to choose from.
    let startEmpty: (() -> Void)?
    /// The page of all the routines. Nil on a server with no exercises to make one from.
    let openList: (() -> Void)?
    var run: (() -> Void)?

    private static let card = "card"

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let startEmpty { EmptyWorkoutCard(sizes: sizes, start: startEmpty).padding(.bottom, 8) }
                    if let chosen {
                        TrainRoutineBigCard(card: chosen, sizes: sizes, start: { start(chosen.routineID) },
                                            open: { open(chosen.routineID) })
                            .id(Self.card)
                        TrainInReach(levels: chosen.inReach, snapshots: snapshots, sizes: sizes)
                    }
                    if run != nil || openList != nil {
                        HStack(spacing: sizes.tileGap) {
                            if let run { TrainRunTile(isPad: sizes.start > 62, open: run) }
                            if let openList { TrainRoutinesTile(isPad: sizes.start > 62, open: openList) }
                        }
                        .padding(.top, chosen == nil ? 0 : sizes.tileGap)
                    }
                    let others = home.routines.filter { $0.routineID != chosen?.routineID }
                    TrainRoutineList(routines: others, chosenID: nil, isEmpty: home.routines.isEmpty, sizes: sizes) { id in
                        choose(id)
                        // The card is above: from far down the list a tap would seem to do nothing.
                        withAnimation(.easeInOut(duration: 0.28)) { scroll.scrollTo(Self.card, anchor: .top) }
                    }
                    .padding(.top, chosen == nil ? 0 : 9)
                }
            }
            .scrollIndicators(.hidden)
        }
    }
}
