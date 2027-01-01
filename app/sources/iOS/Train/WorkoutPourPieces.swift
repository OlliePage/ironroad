import IronroadCore
import SwiftUI

/// The sizes the boards give the finish, before Save and after it: `Save`,
/// `RushDone` and `RushNine` on iPhone, `PadFinish`, `PadRushDone` and
/// `PadRushNarrow` on iPad.
struct FinishSizes {
    let size: CGFloat, total: CGFloat, totalLine: CGFloat, totalTop: CGFloat, noSets: CGFloat, caption: CGFloat, captionTop: CGFloat
    /// From the top of the page to the skills, whatever stands above them.
    let head: CGFloat, smallHead: CGFloat
    let row: CGFloat, rowGap: CGFloat, icon: CGFloat, name: CGFloat, bar: CGFloat, light: CGFloat, barTop: CGFloat
    /// The rows of a run's finish, where there are more skills than the tall ones have room for.
    var smallRow: CGFloat
    var smallRowGap: CGFloat, smallIcon: CGFloat, smallName: CGFloat, smallNameWidth: CGFloat, smallBar: CGFloat, smallGain: CGFloat
    let save: CGFloat, saveText: CGFloat, keep: CGFloat, keepText: CGFloat, discard: CGFloat
    /// How far the empty top of the book's picture reaches up under the last
    /// skill. The iPad's page is lower than the board's and has no other room.
    let bookRise: CGFloat
    let book: CGFloat, saved: CGFloat, savedTop: CGFloat, note: CGFloat, noteTop: CGFloat, done: CGFloat, doneText: CGFloat
    /// From the top of the book to DONE.
    let ending: CGFloat
    let foot: CGFloat

    static let mostTallRows = 3

    static let phone = FinishSizes(
        size: 20, total: 92, totalLine: 78, totalTop: 10, noSets: 52, caption: 26, captionTop: 2, head: 168, smallHead: 158,
        row: 74, rowGap: 14, icon: 56, name: 26, bar: 16, light: 5, barTop: 6,
        smallRow: 38, smallRowGap: 12, smallIcon: 32, smallName: 21, smallNameWidth: 138, smallBar: 13, smallGain: 66,
        save: 68, saveText: 28, keep: 56, keepText: 24, discard: 48,
        bookRise: 0, book: 100, saved: 26, savedTop: 12, note: 20, noteTop: 7, done: 60, doneText: 24, ending: 256, foot: 34)

    /// The matched iPhone pour, measured inside FinishColumns. Leave room
    /// for one highlight above the forge button. Longer lists still scroll.
    static func phoneMatch(page: CGSize, skills: Int) -> FinishSizes {
        let base = phone
        let narrow = page.width > 0 && page.width < 340
        let short = page.height > 0 && page.height < 680
        let head: CGFloat = short ? 148 : 172
        let foot: CGFloat = 10
        // The button has 8 points above it and the page adds 4 below the foot.
        let room = page.height - head - base.done - foot - 12 - 116
        let pitch = page.height > 0 ? (room / CGFloat(max(1, skills))).rounded(.down) : 56
        return FinishSizes(
            size: narrow ? 18 : base.size, total: short ? 76 : 84, totalLine: short ? 66 : 74,
            totalTop: short ? 6 : 10, noSets: base.noSets, caption: narrow ? 22 : 24, captionTop: 6,
            head: head, smallHead: head,
            row: base.row, rowGap: base.rowGap, icon: base.icon, name: base.name, bar: base.bar, light: base.light, barTop: base.barTop,
            smallRow: min(56, max(base.smallRow, pitch)), smallRowGap: narrow ? 6 : 10, smallIcon: narrow ? 28 : 34,
            smallName: narrow ? 19 : base.smallName, smallNameWidth: narrow ? 112 : 126,
            smallBar: base.smallBar, smallGain: narrow ? 60 : 72,
            save: base.save, saveText: base.saveText, keep: base.keep, keepText: base.keepText, discard: base.discard,
            bookRise: base.bookRise, book: base.book, saved: base.saved, savedTop: base.savedTop, note: base.note, noteTop: base.noteTop,
            done: base.done, doneText: base.doneText, ending: base.ending, foot: foot)
    }

    static let pad = FinishSizes(
        size: 26, total: 112, totalLine: 92, totalTop: 16, noSets: 64, caption: 30, captionTop: 6, head: 180, smallHead: 180,
        row: 92, rowGap: 18, icon: 66, name: 31, bar: 18, light: 6, barTop: 7,
        smallRow: 46, smallRowGap: 16, smallIcon: 40, smallName: 25, smallNameWidth: 176, smallBar: 15, smallGain: 84,
        save: 76, saveText: 32, keep: 64, keepText: 26, discard: 64,
        bookRise: 10, book: 80, saved: 30, savedTop: 4, note: 22, noteTop: 2, done: 76, doneText: 32, ending: 152, foot: 40)
}

/// The page of the finish: on a wide iPad the exercises keep their place at the left.
struct FinishColumns<List: View, Work: View>: View {
    let isPad: Bool
    let contentPadding: CGFloat
    var hasList = true
    @ViewBuilder let list: (_ isUpright: Bool) -> List
    @ViewBuilder let work: Work

    var body: some View {
        GeometryReader { proxy in
            let layout = TrainPageLayout.make(size: proxy.size)
            if hasList {
                HStack(alignment: .top, spacing: layout.work.minX - (layout.exercises?.maxX ?? 0)) {
                    if let column = layout.exercises { list(column.width < 300).frame(width: column.width) }
                    work.padding(.leading, isPad && layout.work.width >= 640 ? 16 : 0)
                }
            } else {
                work
            }
        }
        .padding(.horizontal, isPad ? contentPadding : 16)
    }
}

/// What the workout was, its XP, and a word under that.
struct FinishHeading: View {
    /// Nil on iPad, whose page has them for its title.
    let words: String?
    /// Nil where there is none to show.
    let figure: String?
    var noFigure = ""
    let caption: String
    var captionColour = IronroadStyle.figure
    let sizes: FinishSizes

    var body: some View {
        VStack(spacing: 0) {
            if let words {
                IronroadStyle.wordsText(words, size: sizes.size)
                    .font(IronroadStyle.gameFont(size: sizes.size))
                    .foregroundStyle(IronroadStyle.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
                    .accessibilityIdentifier("train.finish.size")
            }
            IronroadStyle.numberText(figure ?? noFigure, size: figure == nil ? sizes.noSets : sizes.total)
                .font(IronroadStyle.gameFont(size: figure == nil ? sizes.noSets : sizes.total))
                .foregroundStyle(IronroadStyle.figure)
                .shadow(color: .black, radius: 0, x: figure == nil ? 3 : 4, y: figure == nil ? 3 : 4)
                .lineLimit(1)
                // Only for its width: the line is lower than the face's own.
                .minimumScaleFactor(0.5)
                .fixedSize(horizontal: false, vertical: true)
                .frame(height: sizes.totalLine)
                .padding(.top, sizes.totalTop)
                .accessibilityIdentifier("train.finish.total")
            if figure != nil {
                IronroadStyle.wordsText(caption, size: sizes.caption)
                    .font(IronroadStyle.gameFont(size: sizes.caption))
                    .foregroundStyle(captionColour)
                    .multilineTextAlignment(.center)
                    .padding(.top, sizes.captionTop)
                    .accessibilityIdentifier("train.finish.caption")
            }
        }
        .frame(maxWidth: .infinity)
        // A long name takes another line, and the skills go down with it.
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// One skill of the finish. The same view before Save and after it, so nothing
/// moves when the button is pressed.
struct FinishSkillRow: View {
    let skill: Skill
    let level: Int
    let progress: Double
    let gain: String
    var gainColour = IronroadStyle.muted
    var levelColour = IronroadStyle.figure
    /// Seconds since the banner of its new level dropped.
    var risenFor: TimeInterval?
    /// Of a run: the level it stood at before, told beside the one it has now.
    var from: Int?
    let sizes: FinishSizes
    let isSmall: Bool

    var body: some View {
        Group {
            if isSmall { small } else { tall }
        }
        .containerIdentifier("train.finish.skill.\(skill.rawValue)")
    }

    private var tall: some View {
        HStack(spacing: sizes.rowGap) {
            icon(sizes.icon)
            VStack(spacing: sizes.barTop) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    name(sizes.name)
                    Spacer(minLength: 0)
                    gain(sizes.name)
                }
                .frame(height: sizes.name)
                bar(sizes.bar, light: sizes.light)
            }
        }
        .frame(height: sizes.row)
    }

    private var small: some View {
        HStack(spacing: sizes.smallRowGap) {
            icon(sizes.smallIcon)
            Group {
                if let from {
                    HStack(spacing: 5) {
                        Text(skill.displayName).font(IronroadStyle.gameFont(size: sizes.smallName)).foregroundStyle(IronroadStyle.cream)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        LevelSteps(from: from, to: level, size: sizes.smallName)
                    }
                } else {
                    name(sizes.smallName).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(width: sizes.smallNameWidth, alignment: .leading)
            bar(sizes.smallBar, light: (sizes.smallBar * 0.35).rounded())
            gain(sizes.smallName).frame(minWidth: sizes.smallGain, alignment: .trailing)
        }
        .frame(minHeight: sizes.smallRow)
    }

    private func icon(_ size: CGFloat) -> some View {
        SkillIcon(skill: skill).frame(width: size, height: size)
            .background {
                if let ring = PourMotion.ring(risenFor) {
                    Circle().stroke(IronroadStyle.figure.opacity(ring.opacity), lineWidth: 3)
                        .padding(-PourMotion.ringReach * ring.spread)
                }
            }
    }

    private func name(_ size: CGFloat) -> some View {
        Text("\(Text(skill.displayName).foregroundStyle(IronroadStyle.cream)) \(Text(String(level)).foregroundStyle(levelColour))")
            .font(IronroadStyle.gameFont(size: size))
    }

    private func gain(_ size: CGFloat) -> some View {
        IronroadStyle.numberText(gain, size: size)
            .font(IronroadStyle.gameFont(size: size))
            .foregroundStyle(gainColour)
            .fixedSize()
    }

    /// The least of it that can be seen, at the bar's rounded end.
    private static let sliver: CGFloat = 3

    private func bar(_ height: CGFloat, light: CGFloat) -> some View {
        // A new level starts the bar again. It stands so for as long as its
        // banner does, and with nothing in it that would look like a fault.
        let least = progress > 0 || risenFor != nil ? Self.sliver : 0
        return GeometryReader { proxy in
            TrainPalette.roadGround
                .overlay(alignment: .leading) {
                    TrainPalette.good
                        .overlay(alignment: .top) { Color(hex: 0x8BF5B2).frame(height: light) }
                        .frame(width: max(least, proxy.size.width * CGFloat(progress)))
                }
                .clipShape(RoundedRectangle(cornerRadius: 4))
        }
        .frame(height: height)
    }
}

/// What moves in the pour beside the figures, by its own clock. `WorkoutPourPlan` has the rest.
enum PourMotion {
    static let slide: TimeInterval = 0.3
    static let ringReach: CGFloat = 22
    private static let ringTime: TimeInterval = 0.7, fallTime: TimeInterval = 0.7

    /// How much of the way down the banner is: it comes and goes the same way.
    static func bannerDown(_ elapsed: TimeInterval, of time: TimeInterval) -> Double {
        let part = min(1, max(0, min(elapsed, time - elapsed) / slide))
        return 1 - (1 - part) * (1 - part)
    }

    /// Two gold rings, one after the other, from the raised skill's drawing.
    static func ring(_ elapsed: TimeInterval?) -> (spread: Double, opacity: Double)? {
        guard let elapsed, elapsed >= 0, elapsed < 2 * ringTime else { return nil }
        // It bursts out and slows down, as the board's does.
        let left = 1 - elapsed.truncatingRemainder(dividingBy: ringTime) / ringTime
        return (1 - left * left, left * left)
    }

    struct Square { let x: CGFloat, y: CGFloat, drift: CGFloat }
    /// From the middle of the total's foot, and how far each goes to the side.
    static let squares: [Square] = [
        .init(x: -51, y: 0, drift: -60), .init(x: -14, y: 13, drift: -7), .init(x: 23, y: 2, drift: 46), .init(x: -50, y: 15, drift: -31),
        .init(x: -13, y: 4, drift: 22), .init(x: 24, y: 17, drift: -55), .init(x: -49, y: 6, drift: -2), .init(x: -12, y: 19, drift: 51),
        .init(x: 25, y: 8, drift: -26), .init(x: -48, y: 21, drift: 27),
    ]
    /// On iPad they pass at both sides of the word under the total.
    static let padSquares: [Square] = [
        .init(x: -104, y: 0, drift: 4), .init(x: 44, y: 13, drift: -6), .init(x: -84, y: 2, drift: 8), .init(x: 62, y: 15, drift: 6),
        .init(x: -64, y: 4, drift: -4), .init(x: 80, y: 17, drift: 5), .init(x: -96, y: 6, drift: 14), .init(x: 52, y: 19, drift: -2),
        .init(x: -72, y: 8, drift: -8), .init(x: 70, y: 21, drift: 10),
    ]

    static func fall(_ index: Int, at elapsed: TimeInterval) -> (part: Double, opacity: Double) {
        let part = (elapsed + 0.07 * Double(index)).truncatingRemainder(dividingBy: fallTime) / fallTime
        return (part, max(0, min(1, part / 0.15, (1 - part) / 0.15)))
    }
}

/// Gold squares on their way from the total to the row being filled.
struct PourSquares: View {
    let elapsed: TimeInterval
    let from: CGFloat
    let to: CGFloat
    let isPad: Bool

    var body: some View {
        Canvas { context, size in
            for (index, square) in (isPad ? PourMotion.padSquares : PourMotion.squares).enumerated() {
                let (part, opacity) = PourMotion.fall(index, at: elapsed)
                let place = CGRect(x: size.width / 2 + square.x + square.drift * part, y: from + square.y + (to - from) * part, width: 10, height: 10)
                context.opacity = opacity
                context.fill(Path(place), with: .color(Color(hex: 0xB98A12)))
                context.fill(Path(CGRect(x: place.minX, y: place.minY, width: 7, height: 7)), with: .color(IronroadStyle.figure))
            }
        }
        .allowsHitTesting(false)
    }
}

/// "Your Chest level is now 56." or "Chest pet found" on the game's parchment,
/// or "Back to level 56" in plain ink. It hides the total and no row.
struct PourBanner: View {
    private let subject: LevelUpSubject
    private let title: String
    private let words: String
    private let isRegained: Bool
    /// The won pet it names, drawn at the foot of its skill.
    private let pet: Skill?
    private let isPad: Bool

    init(notice: LevelUpNotificationPreview, isPad: Bool) {
        subject = notice.subject
        title = notice.title
        words = notice.body
        isRegained = notice.isRegained
        pet = nil
        self.isPad = isPad
    }

    init(pet: Skill, isPad: Bool) {
        subject = .skill(pet)
        title = PetWinPresentation.title(pet)
        words = PetWinPresentation.note(pets: 1)
        isRegained = false
        self.pet = pet
        self.isPad = isPad
    }

    static func height(isPad: Bool) -> CGFloat { isPad ? 104 : 108 }
    private static func icon(isPad: Bool) -> CGFloat { isPad ? 76 : 66 }
    private static func gap(isPad: Bool) -> CGFloat { isPad ? 20 : 14 }
    private static func side(isPad: Bool) -> CGFloat { isPad ? 23 : 17 }
    static func titleSize(isPad: Bool) -> CGFloat { isPad ? 36 : 28 }
    static func wordsSize(isPad: Bool) -> CGFloat { isPad ? 27 : 21 }
    /// What its words have of a banner so wide.
    static func room(in width: CGFloat, isPad: Bool) -> CGFloat { width - 2 * side(isPad: isPad) - icon(isPad: isPad) - gap(isPad: isPad) }

    var body: some View {
        let icon = Self.icon(isPad: isPad), titleSize = Self.titleSize(isPad: isPad), wordsSize = Self.wordsSize(isPad: isPad)
        HStack(spacing: Self.gap(isPad: isPad)) {
            Group {
                if let pet { PhonePetArt(skill: pet, owned: true, mark: 36) } else { LevelUpSubjectIcon(subject: subject) }
            }
            .frame(width: icon, height: icon)
            VStack(alignment: .leading, spacing: 0) {
                IronroadStyle.wordsText(title, size: titleSize)
                    .font(IronroadStyle.gameFont(size: titleSize)).foregroundStyle(isRegained ? IronroadStyle.darkLabel : Color(hex: 0x1410C8))
                IronroadStyle.wordsText(words, size: wordsSize)
                    .font(IronroadStyle.gameFont(size: wordsSize)).foregroundStyle(IronroadStyle.darkLabel)
                    .accessibilityIdentifier("train.pour.banner")
            }
            .fixedSize(horizontal: false, vertical: true)
            // A spacer after it would take a second gap, and the sentence of a pet needs that room for its one line.
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Self.side(isPad: isPad))
        .frame(height: Self.height(isPad: isPad))
        .background {
            Color(hex: 0xE9D0A4).overlay { Image("RoadwardenParchment").resizable().scaledToFill() }.clipped()
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(IronroadStyle.phoneFrame, lineWidth: 3) }
        .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Color(hex: 0xC89A4A), lineWidth: 1).padding(-1) }
    }
}

/// A run, ride or row inside the workout, paid by itself: no level and no bar,
/// so it is not taken for another skill.
struct FinishExtraRow: View {
    let line: FinishExtraLine
    let sizes: FinishSizes
    let isSmall: Bool

    var body: some View {
        let picture = isSmall ? sizes.smallIcon + 8 : sizes.icon, name = isSmall ? sizes.smallName : sizes.name
        HStack(spacing: isSmall ? sizes.smallRowGap : sizes.rowGap) {
            PhoneLogIcon.exercise(templateID: line.templateID)
                .frame(width: picture, height: picture)
                .padding(isSmall ? -4 : 0)
            IronroadStyle.wordsText(line.title, size: name)
                .font(IronroadStyle.gameFont(size: name))
                .foregroundStyle(IronroadStyle.cream)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            IronroadStyle.numberText(XPFormat.signed(line.xp), size: name)
                .font(IronroadStyle.gameFont(size: name))
                .foregroundStyle(IronroadStyle.figure)
                .fixedSize()
        }
        .frame(minHeight: isSmall ? 40 : sizes.row)
        .containerIdentifier("train.finish.extra")
    }
}

/// The prizes of the workout, side by side: a best, the Kinetics and the sets
/// that beat last time or fell short of it. Each has as much of the width as the others.
struct FinishPrizes: View {
    struct Sizes {
        let art: CGFloat, figure: CGFloat, note: CGFloat, name: CGFloat, gap: CGFloat
        static let phone = Sizes(art: 50, figure: 20, note: 17, name: 17, gap: 4)
        static let pad = Sizes(art: 52, figure: 22, note: 18, name: 18, gap: 3)
        static let tall = Sizes(art: 66, figure: 26, note: 20, name: 20, gap: 5)
    }

    let tiles: [FinishTile]
    let sizes: Sizes

    var aboveChest = false
    var details: [FinishRecordGroup] = []
    @State private var showingDetails = false

    private let ink = Color(hex: 0x43210C)
    private let umber = Color(hex: 0x864419)
    private var divider: some View {
        LinearGradient(colors: [.clear, umber.opacity(0.54), .clear], startPoint: .top, endPoint: .bottom)
            .frame(width: 1)
    }

    // A single record normally has its full description in the tile.
    // When the tile shows only a count, keep the lift and its measure here.
    private var breakdown: [FinishRecordGroup] {
        guard case let .record(name, kind, figure, weight, load) = tiles.first else { return details }
        let record = FinishRecordGroup.Record(kind: kind, figure: figure, weightKilograms: weight, load: load)
        return [FinishRecordGroup(id: -1, name: name, records: [record])] + details
    }

    var body: some View {
        if !tiles.isEmpty || !details.isEmpty {
            HStack(alignment: .top, spacing: 0) {
                ForEach(tiles.indices, id: \.self) { index in
                    slot(tiles[index])
                        .padding(.horizontal, 3)
                        .frame(maxWidth: .infinity)
                        .overlay(alignment: .leading) {
                            if index > 0 { divider }
                        }
                }
                // A lift left out entirely may have no compared sets and no records.
                if !details.isEmpty && !tiles.contains(where: { offersDetails($0) }) {
                    detailButton { Text("Set details").frame(minHeight: sizes.art) }
                        .overlay(alignment: .leading) { if !tiles.isEmpty { divider } }
                }
            }
            .font(IronroadStyle.gameFont(size: sizes.figure))
            .multilineTextAlignment(.center)
            .foregroundStyle(ink)
            .padding(.vertical, sizes.art * 0.22)
            .padding(.horizontal, sizes.art * 0.26)
            .background {
                Image("WorkoutParchment").resizable()
                    .clipShape(SkillTileShape(cornerCut: 10))
            }
            .sheet(isPresented: $showingDetails) {
                VStack(spacing: 16) {
                    ScrollView {
                        FinishRecordList(groups: breakdown, sizes: .pad)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    Button(WorkoutLogCopy.done) { showingDetails = false }
                        .buttonStyle(TrainStartButtonStyle(height: 54, text: 24))
                        .accessibilityIdentifier("train.finish.details.done")
                }
                .padding(20)
                .padding(.top, 10)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(IronroadStyle.background)
            }
        }
    }

    private func detailButton<Label: View>(@ViewBuilder label: () -> Label) -> some View {
        Button { showingDetails = true } label: {
            label().frame(maxWidth: .infinity).contentShape(Rectangle())
                .overlay(alignment: .trailing) {
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                        .foregroundStyle(umber)
                }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("train.finish.details")
    }

    private func offersDetails(_ tile: FinishTile) -> Bool {
        switch tile {
        case .record: aboveChest
        case .records: !details.isEmpty
        case .setsBeaten: details.contains { !$0.worse.isEmpty || $0.leftOut != nil }
        default: false
        }
    }

    @ViewBuilder
    private func slot(_ tile: FinishTile) -> some View {
        if offersDetails(tile) {
            detailButton {
                if case .record = tile { prize(.records(count: 1)) }
                else { prize(tile) }
            }
        } else {
            prize(tile)
        }
    }

    @ViewBuilder
    private func prize(_ tile: FinishTile) -> some View {
        switch tile {
        case .record(let name, let kind, let figure, let weight, let load):
            // Without a chest a lone record still spells out the lift and its measure.
            VStack(spacing: sizes.gap) {
                icon("WorkoutRosette")
                IronroadStyle.numberText(WorkoutLogCopy.finishRecordFigure(kind, figure, load: load), size: sizes.figure)
                    .accessibilityIdentifier("train.finish.prize")
                IronroadStyle.wordsText(WorkoutLogCopy.finishRecordNote(kind, weightKilograms: weight, load: load), size: sizes.note)
                IronroadStyle.wordsText(name, size: sizes.name)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .records(let count):
            tally("WorkoutRosette", CountFormat.whole(count), count == 1 ? "record" : "records")
        case .bests(let count):
            tally("WorkoutRosette", CountFormat.whole(count), "new bests")
        case .kinetics(let count):
            tally("WorkoutKinetic", CountFormat.whole(count), "Kinetics")
        case .setsBeaten(let count, short: let short):
            // Keep zero visible when every compared set fell short.
            tally("WorkoutJournal", CountFormat.whole(count), count == 1 ? "better set" : "better sets", short: short)
        }
    }

    private func icon(_ image: String) -> some View {
        // The rosette's tails make the medal smaller than the coin at equal heights.
        let side = sizes.art * (image == "WorkoutRosette" ? 0.84 : 0.72)
        return Image(image).resizable().interpolation(.high).scaledToFit()
            .frame(width: side, height: side)
            .shadow(color: .black.opacity(0.32), radius: 1, y: 1)
    }

    private func tally(_ image: String, _ count: String, _ caption: String, short: Int = 0) -> some View {
        VStack(spacing: sizes.gap / 2) {
            HStack(spacing: 7) {
                icon(image)
                IronroadStyle.numberText(count, size: sizes.figure * 2)
                    .foregroundStyle(Color(hex: 0x301908))
                    .lineLimit(1)
                    .minimumScaleFactor(0.45)
                    .accessibilityIdentifier("train.finish.prize")
            }
            .frame(height: sizes.art * 0.82)
            Text(caption)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if short > 0 {
                Text(WorkoutLogCopy.setsShort(short))
                    .font(IronroadStyle.gameFont(size: sizes.name))
                    .foregroundStyle(Color(hex: 0x7A2610))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The closed painting has clear space above the dome. Centre the wood
/// (28% to 96% down the canvas), keeping the light behind the straps.
private struct ChestSeam: Shape {
    func path(in rect: CGRect) -> Path {
        // Trace the three exposed joins, stopping at the lock and iron bands.
        var path = Path()
        for (from, to) in [(CGPoint(x: 100, y: 284), CGPoint(x: 177, y: 299)),
                           (CGPoint(x: 216, y: 307), CGPoint(x: 307, y: 325)),
                           (CGPoint(x: 381, y: 322), CGPoint(x: 439, y: 289))] {
            path.move(to: from)
            path.addLine(to: to)
        }
        return path.applying(CGAffineTransform(scaleX: rect.width / 500, y: rect.height / 500))
    }
}

struct WaitingWorkoutChest: View {
    let side: CGFloat
    let still: Bool
    @State private var bright = false

    var body: some View {
        let amber = Color(hex: 0xFFA31D)
        let gold = Color(hex: 0xFFDD57)
        ZStack {
            Ellipse()
                .fill(RadialGradient(colors: [gold, amber.opacity(0.55), amber.opacity(0)], center: .center,
                                     startRadius: side * 0.18, endRadius: side * 0.68))
                .frame(width: side * 1.45, height: side * 1.45)
                .scaleEffect(y: 0.56)
                .offset(y: side * 0.1)
                .opacity(bright ? 1 : 0.62)
            // A few sparks escape around the sides, behind the closed lid.
            ForEach(0..<14, id: \.self) { i in
                let scale = CGFloat((i * 7) % 5 + 2) / 400
                let x = CGFloat(i % 2 == 0 ? -1 : 1) * (0.30 + CGFloat((i * 3) % 7) * 0.04)
                let y = CGFloat((i * 5) % 13) * 0.035 - 0.20
                Circle().fill(i.isMultiple(of: 3) ? Color.white : gold)
                    .frame(width: side * scale, height: side * scale)
                    .shadow(color: amber, radius: 2)
                    .offset(x: side * x, y: side * (y - (bright ? 0.07 : 0)))
                    .opacity(bright ? 1 : 0.3)
            }
            Image(RoadwardenCasketRig.closedImageName).resizable().scaledToFit()
                .frame(width: side, height: side)
                .shadow(color: amber.opacity(bright ? 0.95 : 0.65), radius: side * 0.045)
            ChestSeam()
                .stroke(Color(hex: 0xFFFDE2), lineWidth: side * 0.009)
                .frame(width: side, height: side)
                .shadow(color: gold, radius: 2)
                .shadow(color: amber, radius: 6)
                .shadow(color: gold, radius: 10)
                .opacity(bright ? 1 : 0.72)
                .blendMode(.plusLighter)
        }
        .frame(width: side, height: side)
        .offset(y: -side * 0.12)
        .onAppear {
            if still { bright = true }
            else { withAnimation(.easeInOut(duration: 1.55).repeatForever()) { bright = true } }
        }
    }
}
