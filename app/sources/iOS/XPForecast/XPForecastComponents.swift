import IronroadCore
import SwiftUI

// Pieces shared by every XP Forecast screen, in the app's own chrome:
// IronroadStyle colours, the game font, skill icons and stone surfaces.

/// An estimate: "≈ 9,738" in a dashed gold box. Never used for earned XP.
struct XPForecastEstimateBadge: View {
    let xp: Double
    var size: CGFloat = 17

    var body: some View {
        IronroadStyle.numberText(XPForecastText.estimate(xp), size: size)
            .foregroundStyle(IronroadStyle.levelUp)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .overlay {
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(IronroadStyle.phoneBronze, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            }
    }
}

/// What planned training is worth. When nothing in it could be estimated it
/// says so: "≈ 0" would read as training worth nothing.
struct XPForecastEstimate: View {
    let xp: Double?
    var size: CGFloat = 17

    var body: some View {
        if let xp {
            XPForecastEstimateBadge(xp: xp, size: size)
        } else {
            Text("Not estimated").font(IronroadStyle.font(.body, size: 16)).foregroundStyle(IronroadStyle.lagging)
        }
    }
}

struct XPForecastSessionEstimate: View {
    let session: XPForecastSessionPayload
    var size: CGFloat = 17

    var body: some View {
        XPForecastEstimate(xp: session.coverage.estimatedExerciseCount > 0 ? session.xp : nil, size: size)
    }
}

/// XP already earned: "+9,214" in a solid green box.
struct XPForecastEarnedBadge: View {
    let xp: Double
    var size: CGFloat = 17

    var body: some View {
        IronroadStyle.numberText(XPForecastText.earned(xp), size: size)
            .foregroundStyle(IronroadStyle.progress)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .overlay {
                RoundedRectangle(cornerRadius: 4).strokeBorder(Color(hex: 0x2F7A4D), lineWidth: 1)
            }
    }
}

/// What a day has earned: what was done, its XP and any Kinetics.
struct XPForecastEarnedRow: View {
    let actual: XPForecastActualDayPayload

    var body: some View {
        HStack(spacing: 8) {
            Text(actual.titles.joined(separator: " · ").isEmpty ? "Training" : actual.titles.joined(separator: " · "))
                .font(IronroadStyle.gameFont(size: 19)).foregroundStyle(IronroadStyle.cream)
                .lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 4)
            XPForecastEarnedBadge(xp: actual.xp)
            if actual.kineticsForged > 0 { XPForecastKinetics(text: "+\(actual.kineticsForged)", size: 15) }
        }
    }
}

/// The Kinetics coin and a count: "+7".
struct XPForecastKinetics: View {
    let text: String
    var size: CGFloat = 17

    var body: some View {
        HStack(spacing: 3) {
            KineticCoin().frame(width: size + 1, height: size + 1)
            Text(text).font(IronroadStyle.gameFont(size: size)).foregroundStyle(IronroadStyle.levelUp)
        }
        .fixedSize()
    }
}

/// Earned progress in green, planned gain in a plain muted gold; no
/// stripes or dotted outlines.
struct XPForecastProgressBar: View {
    let earned: Double
    var planned: Double = 0
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let earnedWidth = width * min(1, max(0, earned))
            let plannedWidth = width * min(1, max(0, earned + planned)) - earnedWidth
            ZStack(alignment: .leading) {
                Capsule().fill(.black.opacity(0.48))
                HStack(spacing: 0) {
                    Rectangle().fill(IronroadStyle.progress).frame(width: earnedWidth)
                    Rectangle().fill(IronroadStyle.levelUp.opacity(0.45)).frame(width: max(0, plannedWidth))
                }
                .clipShape(Capsule())
            }
        }
        .frame(height: height)
    }
}

/// ‹  This week · 5–11 Oct  (house)  ›. The house returns to today. There
/// already, it is not shown on iPhone, where the title then stands in the middle.
struct XPForecastPeriodNavigator: View {
    let label: String
    let isCurrent: Bool
    let canGoBack: Bool
    let back: () -> Void
    let forward: () -> Void
    let home: () -> Void
    var identifier = "phone.forecast.period"
    var labelSize: CGFloat = 16
    var spacing: CGFloat = 8
    /// On iPad ‹ and › stand close to the title. The house only dims there, or › would move from under the finger.
    var keepsHome = false

    var body: some View {
        HStack(spacing: spacing) {
            pageButton("‹", enabled: canGoBack, action: back).accessibilityIdentifier("\(identifier).previous")
            Text(label)
                .font(IronroadStyle.gameFont(size: labelSize))
                .foregroundStyle(IronroadStyle.cream)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
            if keepsHome || !isCurrent { house }
            pageButton("›", enabled: true, action: forward).accessibilityIdentifier("\(identifier).next")
        }
    }

    private var house: some View {
        Button(action: home) {
            Image(systemName: "house")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color(hex: 0xE2C27A))
                .frame(width: 28, height: 28)
                .overlay { Circle().stroke(IronroadStyle.phoneBronze, lineWidth: 1) }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isCurrent ? 0.35 : 1)
        .disabled(isCurrent)
        .accessibilityIdentifier("\(identifier).today")
    }

    private func pageButton(_ glyph: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(glyph)
                .font(IronroadStyle.font(.body, size: 24))
                .foregroundStyle(IronroadStyle.figure)
                .frame(width: 36, height: 36)
                .background(IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).stroke(Color(hex: 0x4A3D2A), lineWidth: 1) }
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.35)
        .disabled(!enabled)
    }
}

/// The tick for a picked routine or a done day. Its place sets the colour.
struct XPForecastTick: View {
    let size: CGFloat

    var body: some View {
        Image(systemName: "checkmark").font(.system(size: size, weight: .black))
    }
}

/// A planned session that was not done: amber, wherever a done one is green.
enum XPForecastMissed {
    static let word = "Missed"
    static let fill = Color(hex: 0x38260F)
    static let edge = IronroadStyle.laggingTile
}

struct XPForecastCross: View {
    let size: CGFloat

    var body: some View {
        Path { path in
            for (from, to) in [(CGPoint.zero, CGPoint(x: size, y: size)), (CGPoint(x: size, y: 0), CGPoint(x: 0, y: size))] {
                path.move(to: from)
                path.addLine(to: to)
            }
        }
        .stroke(IronroadStyle.lagging, lineWidth: size * 0.24)
        .frame(width: size, height: size)
        .padding(size * 0.1)
    }
}

/// What a day gone by was planned for and did not get, a line each.
struct XPForecastMissedRows: View {
    let titles: [String]
    var size: CGFloat = 19

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(titles.enumerated()), id: \.offset) { _, title in
                HStack(spacing: 8) {
                    Text(title).font(IronroadStyle.gameFont(size: size)).foregroundStyle(IronroadStyle.cream)
                        .lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 4)
                    XPForecastCross(size: 13)
                    Text(XPForecastMissed.word).font(IronroadStyle.gameFont(size: size * 0.85)).foregroundStyle(IronroadStyle.lagging)
                }
            }
        }
        .containerIdentifier("phone.forecast.missed")
    }
}

/// One day of the strip. Gold border marks today only; a tapped day takes a
/// bronze fill; a done day is green and shows what was earned; a missed one is
/// amber, and a done one with a session missed beside it has the cross.
struct XPForecastDayTile: View {
    let tile: XPForecastWeekModel.Tile
    let isSelected: Bool
    var compact = false
    var rivalTrains = false

    var body: some View {
        VStack(spacing: 2) {
            Text(compact ? String(tile.weekday.prefix(1)) : tile.weekday)
                .font(IronroadStyle.font(.label, size: 13))
                .tracking(0.8)
                .foregroundStyle(isSelected || tile.isToday ? IronroadStyle.figure : IronroadStyle.muted)
            Spacer(minLength: 0)
            icon
            Spacer(minLength: 0)
            // The levels a day brings have the place of its date only where there is none.
            if !compact {
                Text("\(tile.day.day)")
                    .font(IronroadStyle.gameFont(size: 15))
                    .foregroundStyle(tile.isToday ? IronroadStyle.figure : IronroadStyle.cream)
            } else if tile.levels > 0 {
                Text("+\(tile.levels)")
                    .font(IronroadStyle.gameFont(size: 13))
                    .foregroundStyle(IronroadStyle.progress)
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 2)
        .frame(maxWidth: .infinity)
        .frame(height: compact ? 70 : 84)
        .background { RivalForecastTint(shown: rivalTrains, radius: 5) }
        .background(fill, in: RoundedRectangle(cornerRadius: 5))
        .overlay {
            RoundedRectangle(cornerRadius: 5).strokeBorder(edge, lineWidth: tile.isToday ? 2 : (isTraining ? 2 : 1))
        }
        .overlay(alignment: .topTrailing) {
            if tile.raisesPower {
                Image("EquipmentWeapon").resizable().interpolation(.none).scaledToFit()
                    .frame(width: 12, height: 14).padding(3)
            }
        }
        .overlay(alignment: .topLeading) {
            if tile.state == .done, !tile.missed.isEmpty { XPForecastCross(size: 8).padding(4) }
        }
        .opacity(tile.state == .past ? 0.55 : 1)
    }

    private var isTraining: Bool { !tile.sessions.isEmpty || tile.actual != nil }

    @ViewBuilder
    private var icon: some View {
        switch tile.icon {
        case .skill(let skill):
            SkillIcon(skill: skill).frame(width: compact ? 26 : 30, height: compact ? 26 : 30)
        case .done:
            XPForecastTick(size: 18).foregroundStyle(IronroadStyle.progress).frame(height: compact ? 26 : 30)
        case .missed:
            XPForecastCross(size: 18).frame(height: compact ? 26 : 30)
        case .add:
            Text("+").font(IronroadStyle.font(.body, size: 29)).foregroundStyle(tile.isToday ? IronroadStyle.phoneBronze : Color(hex: 0x55524A))
        case .blank:
            Color.clear.frame(height: compact ? 26 : 30)
        }
    }

    private var fill: Color {
        if isSelected { return Color(hex: 0x5A4A2A) }
        if tile.state == .done { return Color(hex: 0x1E3A27) }
        if tile.state == .missed { return XPForecastMissed.fill }
        if tile.isToday { return Color(hex: 0x3A2F1A) }
        return isTraining ? IronroadStyle.skillStone : IronroadStyle.well
    }

    private var edge: Color {
        if tile.isToday { return IronroadStyle.figure }
        if isSelected { return Color(hex: 0xC8A060) }
        if tile.state == .done { return Color(hex: 0x2F7A4D) }
        if tile.state == .missed { return XPForecastMissed.edge }
        return isTraining ? IronroadStyle.skillEdge : IronroadStyle.frame
    }
}

/// A light lip inside the stone, behind every number and symbol. The
/// existing selection, earned and missed borders are drawn over it.
struct RivalForecastTint: View {
    let shown: Bool
    let radius: CGFloat
    static let plum = Color(hex: 0xE5AEFB)

    var body: some View {
        if shown {
            LinearGradient(colors: [Color(hex: 0x8041AC).opacity(0.9), Color(hex: 0x74339A).opacity(0.64), .clear],
                           startPoint: .bottom, endPoint: UnitPoint(x: 0.5, y: 0.42))
                .overlay(alignment: .bottom) { Rectangle().fill(Self.plum).frame(height: 1.5) }
                .clipShape(RoundedRectangle(cornerRadius: radius - 2))
                .padding(2)
                .allowsHitTesting(false)
        }
    }
}

struct RivalForecastLabel: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title).font(IronroadStyle.gameFont(size: 16)).foregroundStyle(RivalForecastTint.plum)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension View {
    /// Long names get their own line in the detail area. Keep the date,
    /// navigator and totals at their usual size.
    @ViewBuilder func rivalStatus(_ day: RivalForecastDay?) -> some View {
        if let day {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    self.fixedSize(horizontal: true, vertical: false)
                    RivalForecastLabel(day.headline).fixedSize()
                }
                VStack(alignment: .leading, spacing: 4) {
                    self
                    RivalForecastLabel(day.headline)
                }
            }
        } else {
            self
        }
    }
}

/// Seven tiles, Monday to Sunday.
struct XPForecastWeekStrip: View {
    let store: XPForecastPhoneStore
    let model: XPForecastWeekModel
    let selected: Date?
    var compact = false
    var identifier = "phone.forecast.day"
    let onSelect: (XPForecastWeekModel.Tile) -> Void

    var body: some View {
        let marks = PadRivalMarks(store: store, dates: model.tiles.map { $0.day.start })
        HStack(spacing: 4) {
            ForEach(model.tiles) { tile in
                Button { onSelect(tile) } label: {
                    XPForecastDayTile(tile: tile, isSelected: selected == tile.day.start, compact: compact,
                                      rivalTrains: marks.contains(tile.day.start))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("\(identifier).\(tile.day.day)")
            }
        }
    }
}

/// A skill's level in a workout: the level reached, a small gold "+n" for
/// levels gained, and "43 in 2 workouts" for the next one.
struct XPForecastLevelTile: View {
    let skill: Skill
    let level: Int
    let gained: Int
    let next: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(skill.displayName)
                .font(IronroadStyle.gameFont(size: 16))
                .foregroundStyle(IronroadStyle.figure)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .trailing)
            HStack(alignment: .bottom, spacing: 4) {
                SkillIcon(skill: skill).frame(width: 30, height: 30)
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(level)").font(IronroadStyle.gameFont(size: 24)).foregroundStyle(IronroadStyle.progress)
                    if gained > 0 {
                        Text("+\(gained)").font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.figure)
                    }
                }
            }
            if let next {
                // One line, as in the system font it replaced: the wider pixel face
                // wrapped "65 in 7 workouts" and grew the tile.
                Text(next).font(IronroadStyle.font(.body, size: 15)).foregroundStyle(IronroadStyle.cream).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .skillTileSurface(colour: IronroadStyle.skillStone, seed: skill.designSeed &+ 9_100, cornerCut: 6)
    }
}

/// A pushed XP Forecast screen: the title in the game font over the app's
/// dark ground. Inside the phone shell the panel already draws Back above
/// the page (`phoneShellNavigationDepth`), so this adds its own only when
/// shown anywhere else.
struct XPForecastScreen<Content: View>: View {
    let title: String
    var subtitle: String?
    let identifier: String
    /// Above the first of what it shows.
    var top: CGFloat = 14
    @ViewBuilder let content: () -> Content
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isPhoneShellOverlay) private var isOverlay
    /// On iPad it opens inside a pane, which has a ground and a width of its own.
    @Environment(\.shellPaneDepth) private var paneDepth

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                if !isOverlay { backButton }
                XPForecastScreenTitle(title: title, subtitle: subtitle)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, isPane ? 12 : 14)
            .padding(.top, 8)
            .padding(.bottom, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) { content() }
                    .padding(.horizontal, 12)
                    .padding(.top, isPane ? 4 : top)
                    .padding(.bottom, isPane ? 4 : 14)
                    .frame(maxWidth: isPane ? .infinity : 520)
                    .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .background(isPane ? .clear : IronroadStyle.inset)
        }
        .background(isOverlay ? Color.clear : IronroadStyle.well)
        .preferredColorScheme(.dark)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .accessibilityIdentifier(identifier)
    }

    private var isPane: Bool { paneDepth > 0 }

    private var backButton: some View {
        Button { dismiss() } label: {
            Image(systemName: "chevron.left")
                .font(.system(size: 15, weight: .heavy))
                .foregroundStyle(IronroadStyle.figure)
                .frame(width: 36, height: 36)
                .background(IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).stroke(Color(hex: 0x4A3D2A), lineWidth: 1) }
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("phone.forecast.back")
        .swipesBack { dismiss() }
    }
}

/// The title of a pushed XP Forecast screen, and the line under it.
struct XPForecastScreenTitle: View {
    let title: String
    let subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased())
                .font(IronroadStyle.gameFont(size: 26))
                .foregroundStyle(IronroadStyle.figure)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let subtitle {
                Text(subtitle.uppercased())
                    .font(IronroadStyle.font(.body, size: 15))
                    .tracking(1.4)
                    .lineLimit(1)
                    .foregroundStyle(IronroadStyle.muted)
            }
        }
    }
}

/// A small heading: "SKILL BY SKILL" with a caption on the right.
struct XPForecastHeading: View {
    let title: String
    var detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.cream)
            Spacer(minLength: 4)
            if let detail {
                Text(detail).font(IronroadStyle.font(.body, size: 13)).tracking(1.6).foregroundStyle(IronroadStyle.muted)
            }
        }
        .padding(.horizontal, 2)
    }
}

/// The way to an exercise's sets: `open` where the planner on an iPad keeps
/// them, and one of Home's links anywhere else.
struct XPForecastSetsLink<Destination: View, Label: View>: View {
    let exerciseID: String
    let route: (String) -> HomeRoute?
    let open: ((String) -> Void)?
    @ViewBuilder let destination: () -> Destination
    @ViewBuilder let label: () -> Label

    var body: some View {
        if let open {
            Button { open(exerciseID) } label: { label() }
        } else {
            HomeLink(route(exerciseID), destination: destination, label: label)
        }
    }
}

/// The one notice under a planned session's XP for everything the estimate
/// leaves out: "UNWEIGHED", "No forecast available", then each exercise with
/// no weight yet once, ending "Add weight ›", and any other gap on its own line.
struct XPForecastGapNoticeView<Destination: View>: View {
    let notice: XPForecastGapNotice
    /// The set page's place in Home's list of pages, where it has one.
    var route: (String) -> HomeRoute? = { _ in nil }
    var open: ((String) -> Void)?
    let destination: (String) -> Destination

    private let rowHeight: CGFloat = 36
    private let visibleRows = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(notice.heading).font(IronroadStyle.font(.label, size: 13)).tracking(1.6).foregroundStyle(IronroadStyle.lagging)
                // On the heading, not the card: an identifier on the container would mask the rows' own.
                .accessibilityIdentifier("phone.forecast.session.gaps")
            if !notice.unweighed.isEmpty {
                Text(XPForecastGapNotice.unweighedBody).font(IronroadStyle.font(.body, size: 17)).foregroundStyle(IronroadStyle.cream)
            }
            if notice.unweighed.count > visibleRows {
                ScrollView { rows }.frame(height: rowHeight * CGFloat(visibleRows))
            } else {
                rows
            }
            ForEach(notice.others) { row in
                HStack(spacing: 6) {
                    Text(row.title).foregroundStyle(IronroadStyle.cream).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(row.line ?? "").foregroundStyle(IronroadStyle.muted).lineLimit(1)
                }
                .font(IronroadStyle.font(.body, size: 16))
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: 0x4A3D2A), lineWidth: 2) }
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(notice.unweighed) { row in
                if let id = row.exerciseID {
                    XPForecastSetsLink(exerciseID: id, route: route, open: open) {
                        destination(id)
                    } label: { line(row) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("phone.forecast.session.gaps.\(id)")
                } else {
                    line(row)
                }
            }
        }
    }

    private func line(_ row: XPForecastGapNotice.Row) -> some View {
        HStack(spacing: 8) {
            Text(row.title).font(IronroadStyle.font(.body, size: 18)).foregroundStyle(IronroadStyle.cream).lineLimit(1)
            Spacer(minLength: 4)
            if row.exerciseID != nil {
                Text(XPForecastGapNotice.addWeight).font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.figure)
            }
        }
        .frame(minHeight: rowHeight)
        .contentShape(Rectangle())
    }
}

/// The primary bronze button: "Add to day", "Add", "Continue".
struct XPForecastPrimaryButton: View {
    let title: String
    var systemImage: String?
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let systemImage { Image(systemName: systemImage).font(.system(size: 18, weight: .bold)) }
                Text(title).font(IronroadStyle.gameFont(size: 21))
            }
            .foregroundStyle(enabled ? IronroadStyle.figure : IronroadStyle.muted)
            .shadow(color: .black, radius: 0, x: 1, y: 1)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(enabled ? IronroadStyle.phoneSelectedTile : IronroadStyle.frame, in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8).strokeBorder(enabled ? IronroadStyle.figure : Color(hex: 0x55524A), lineWidth: 2)
            }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

/// Loading, failure and empty states inside the forecast's panels.
struct XPForecastStateView: View {
    let title: String
    let message: String
    var showsProgress = false
    var retry: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                if showsProgress { ProgressView().tint(IronroadStyle.progress) }
                Text(title).font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.cream)
            }
            Text(message).font(IronroadStyle.font(.body, size: 16)).foregroundStyle(IronroadStyle.muted).fixedSize(horizontal: false, vertical: true)
            if let retry {
                Button(action: retry) { Text("Try again").frame(minHeight: 44).contentShape(Rectangle()) }
                    .font(IronroadStyle.gameFont(size: 14))
                    .foregroundStyle(IronroadStyle.figure)
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("phone.forecast.retry")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(IronroadStyle.well, border: IronroadStyle.phoneBevelDark, cornerRadius: 6, seed: 9_200)
    }
}

extension XPForecastPhoneStore.Load {
    var failureMessage: String? {
        if case .failed(let message) = self { return message }
        return nil
    }
}

extension Skill {
    init?(forecastRaw raw: String?) {
        guard let raw, let skill = Skill(rawValue: raw) else { return nil }
        self = skill
    }
}

/// The gold "✦ XP FORECAST ✦" band that heads the block on first use and the
/// reveal card.
struct XPForecastBand<Trailing: View>: View {
    var isLarge = false
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 8) {
            Color.clear.frame(width: 14, height: 1)
            XPForecastBandTitle(size: isLarge ? 25 : 18).frame(maxWidth: .infinity)
            trailing().frame(width: 14)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: isLarge ? 56 : 44)
        .background(Color(hex: 0x4B3C27))
        .overlay(alignment: .top) { Rectangle().fill(Color(hex: 0x77502B)).frame(height: 1) }
    }
}

/// "✦ XP FORECAST ✦"
struct XPForecastBandTitle: View {
    var size: CGFloat = 18

    var body: some View {
        HStack(spacing: 8) {
            sparkle
            Text("XP FORECAST").font(IronroadStyle.gameFont(size: size)).tracking(0.7).foregroundStyle(IronroadStyle.figure)
            sparkle
        }
    }

    private var sparkle: some View {
        Image(systemName: "sparkle").font(.system(size: 11, weight: .bold)).foregroundStyle(IronroadStyle.figure)
            .scaleEffect(size / 18)
    }
}

extension XPForecastBand where Trailing == EmptyView {
    init(isLarge: Bool = false) { self.init(isLarge: isLarge, trailing: { EmptyView() }) }
}

/// The card the band sits on: bronze-gold rim with a faint glow.
struct XPForecastGoldCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 8))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: 0xC8A060), lineWidth: 2) }
            .shadow(color: IronroadStyle.figure.opacity(0.18), radius: 9)
    }
}

/// Power in its glowing medallion: "35 › ?" before the reveal, "35 › 36"
/// after, with when it levels underneath.
struct XPForecastPowerMedallion: View {
    let from: Int
    let to: Int?
    var caption: String?
    /// iPad's, with the caption under the whole of it.
    var isLarge = false

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: isLarge ? 24 : 14) {
                Image("EquipmentWeapon").resizable().interpolation(.none).scaledToFit()
                    .frame(width: isLarge ? 64 : 30, height: isLarge ? 64 : 38)
                    .frame(width: isLarge ? 104 : 64, height: isLarge ? 104 : 64)
                    .background(Color(hex: 0x1B160E), in: Circle())
                    .overlay { Circle().strokeBorder(to == nil ? IronroadStyle.phoneBronze : IronroadStyle.figure, lineWidth: 2) }
                    .shadow(color: IronroadStyle.figure.opacity(0.35), radius: 8)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: isLarge ? 20 : 8) {
                        Text("\(from)").font(IronroadStyle.gameFont(size: isLarge ? 62 : 44)).foregroundStyle(IronroadStyle.cream)
                        Text("›").font(IronroadStyle.gameFont(size: isLarge ? 38 : 26)).foregroundStyle(IronroadStyle.phoneBronze)
                        if let to {
                            Text("\(to)").font(IronroadStyle.gameFont(size: after))
                                .foregroundStyle(to > from ? IronroadStyle.progress : IronroadStyle.cream)
                        } else {
                            Text("?").font(IronroadStyle.gameFont(size: after)).foregroundStyle(IronroadStyle.figure)
                                .shadow(color: IronroadStyle.figure.opacity(0.6), radius: 6)
                        }
                    }
                    if let caption, !isLarge { words(caption) }
                }
            }
            .frame(maxWidth: .infinity)
            // Its line is kept while there is nothing to say yet, so that the card never jumps.
            if isLarge { words(caption ?? " ") }
        }
    }

    private var after: CGFloat { isLarge ? 78 : 52 }

    private func words(_ caption: String) -> some View {
        Text(caption).font(IronroadStyle.font(.body, size: isLarge ? 18 : 17)).foregroundStyle(IronroadStyle.cream)
    }
}
