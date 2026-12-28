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
        // With no line under START, as much room there as over the title.
        .padding(.horizontal, sizes.cardPadding.leading)
        .padding(.vertical, sizes.cardPadding.top)
        .background {
            RoundedRectangle(cornerRadius: 8).fill(TrainPalette.card.opacity(0.93))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(TrainPalette.edge) }
        }
        .containerIdentifier("train.empty-workout")
    }
}

/// The levels the routine could bring today, two at the most, and a record it comes near.
struct TrainInReach: View {
    let levels: [XPForecastLevelUpPayload]
    let record: TrainRecordInReach?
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
        if !tiles.isEmpty || record != nil {
            VStack(alignment: .leading, spacing: sizes.headingGaps.bottom) {
                Text(WorkoutLogCopy.inReach)
                    .font(IronroadStyle.gameFont(size: sizes.heading))
                    .foregroundStyle(IronroadStyle.cream)
                if let record {
                    // Three as large as an iPad's do not fit beside its list when it stands upright.
                    ViewThatFits(in: .horizontal) {
                        row(tiles, record, sizes)
                        row(tiles, record, .phone)
                    }
                } else {
                    row(tiles, nil, sizes)
                }
            }
            .padding(.top, sizes.headingGaps.top)
        }
    }

    private func row(_ tiles: [Tile], _ record: TrainRecordInReach?, _ sizes: TrainSizes) -> some View {
        HStack(spacing: sizes.tileGap) {
            ForEach(tiles) { tile($0, sizes, isOfThree: record != nil).accessibilityIdentifier("train.in-reach.\($0.skill.rawValue)") }
            if let record { TrainRecordTile(record: record, sizes: sizes).accessibilityIdentifier("train.in-reach.record") }
        }
        // All as high as the highest, which a long name may be.
        .fixedSize(horizontal: false, vertical: true)
    }

    private func tile(_ tile: Tile, _ sizes: TrainSizes, isOfThree: Bool) -> some View {
        HStack(spacing: sizes.tilePadding - (isOfThree ? 4 : 2)) {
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
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, sizes.tilePadding + (isOfThree ? 0 : 2))
        .padding(.trailing, isOfThree ? 4 : sizes.tilePadding + 2)
        .padding(.bottom, sizes.bar + sizes.barInset.foot + 3)
        .modifier(TrainTileStone(height: sizes.tile))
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

/// The face of a tile in reach.
private struct TrainTileStone: ViewModifier {
    let height: CGFloat

    func body(content: Content) -> some View {
        let shape = EquipmentChamferedRectangle(cornerCut: 7)
        content
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: .infinity)
            .background {
                shape.fill(LinearGradient(colors: [Color(hex: 0x565654), Color(hex: 0x434341)], startPoint: .top, endPoint: .bottom))
            }
            .overlay { shape.inset(by: 2).strokeBorder(Color(hex: 0x312F2D), lineWidth: 1) }
            .overlay { shape.strokeBorder(IronroadStyle.skillBevel, lineWidth: 2) }
    }
}

/// The lift that is near a record, and the set that would be one.
private struct TrainRecordTile: View {
    let record: TrainRecordInReach
    let sizes: TrainSizes

    private var text: CGFloat { sizes.levelXP + 1 }

    var body: some View {
        // A long word goes under the rosette, where it has the whole of the tile.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: sizes.tilePadding - 4) {
                PhoneNewBestRosette(size: sizes.tileIcon)
                VStack(alignment: .leading, spacing: 0) { name; set }
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    PhoneNewBestRosette(size: (sizes.tileIcon * 0.7).rounded())
                    set.minimumScaleFactor(0.7)
                }
                name
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, sizes.tilePadding)
        .padding(.vertical, 4)
        .padding(.trailing, 4)
        .modifier(TrainTileStone(height: sizes.tile))
    }

    /// As wide as its longest word at the least, so that none is broken.
    private var name: some View {
        ZStack(alignment: .topLeading) {
            line(record.title.components(separatedBy: " ").max { $0.count < $1.count } ?? "").fixedSize().hidden()
            line(record.title).fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(IronroadStyle.cream)
    }

    private var set: some View { line(WorkoutLogCopy.recordInReach(record)).foregroundStyle(IronroadStyle.figure).lineLimit(1) }

    private func line(_ words: String) -> some View {
        IronroadStyle.numberText(words, size: text).font(IronroadStyle.gameFont(size: text))
    }
}

/// TRAIN in one column: the routine to start, what it brings, and the others.
struct TrainScreen: View {
    let home: TrainHomePayload
    let newIDs: Set<String>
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
    var openExercises: (() -> Void)?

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
                        TrainInReach(levels: chosen.inReach, record: chosen.recordInReach, snapshots: snapshots, sizes: sizes)
                    }
                    if chosen != nil { tiles }
                    let others = home.routines.filter { $0.routineID != chosen?.routineID }
                    TrainRoutineList(routines: others, newIDs: newIDs, chosenID: nil, isEmpty: home.routines.isEmpty, sizes: sizes) { id in
                        choose(id)
                        // The card is above: from far down the list a tap would seem to do nothing.
                        withAnimation(.easeInOut(duration: 0.28)) { scroll.scrollTo(Self.card, anchor: .top) }
                    }
                    .padding(.top, chosen == nil ? 0 : 9)
                    // With no routine, where they come from stands by the card, as drawn, and the tiles follow.
                    if chosen == nil { tiles }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    @ViewBuilder
    private var tiles: some View {
        if openExercises != nil || openList != nil {
            HStack(spacing: sizes.tileGap) {
                if let openExercises { TrainExercisesTile(isPad: sizes.start > 62, open: openExercises) }
                if let openList { TrainRoutinesTile(isPad: sizes.start > 62, open: openList) }
            }
            .padding(.top, sizes.tileGap)
        }
    }
}
