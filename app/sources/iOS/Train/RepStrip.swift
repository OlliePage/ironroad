import IronroadCore
import SwiftUI

/// The counts a set can be logged with, each with the XP it would pay. A tap
/// logs one. A swipe only looks, and settles on a whole cell.
struct RepStrip: View {
    let xp: [SetXP]
    /// 1 for repetitions, 5 for a hold's seconds.
    let step: Int
    let aim: Int
    /// The fewest repetitions that beat the best one-rep max.
    var record: Int?
    /// Rook's actual count, independent of the selected weight and aim.
    var rook: Int?
    let sizes: SetTableSizes
    let log: (Int) -> Void

    @State private var hasRolledIn = false
    @Environment(\.workoutMoment) private var moment

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.width > 0 {
                Cells(xp: xp, step: step, aim: aim, record: record, rook: rook, sizes: sizes, width: proxy.size.width,
                      shift: 150 * (moment.map(SetHitMotion.roll) ?? (hasRolledIn ? 0 : 1)), log: log)
                    // Another width is another strip, open on the aim: one that
                    // is only resized stops between two cells.
                    .id(proxy.size.width)
                    .onAppear {
                        guard moment == nil, !hasRolledIn else { return }
                        withAnimation(.timingCurve(0.22, 0.61, 0.36, 1, duration: SetHitMotion.rollTime)) { hasRolledIn = true }
                    }
            }
        }
        .frame(height: sizes.stripTop + sizes.cell.height)
    }

    private struct Cells: View {
        let xp: [SetXP]
        let step: Int
        let aim: Int
        let record: Int?
        let rook: Int?
        let sizes: SetTableSizes
        let width: CGFloat
        /// How far it still has to slide in.
        let shift: CGFloat
        let log: (Int) -> Void

        @State private var place: ScrollPosition
        @State private var cut: Cut

        private struct Cut: Equatable {
            let isBefore: Bool, isAfter: Bool
        }

        init(xp: [SetXP], step: Int, aim: Int, record: Int?, rook: Int?, sizes: SetTableSizes, width: CGFloat, shift: CGFloat,
             log: @escaping (Int) -> Void) {
            self.xp = xp
            self.step = step
            self.aim = aim
            self.record = record
            self.rook = rook
            self.sizes = sizes
            self.width = width
            self.shift = shift
            self.log = log
            let strip = StripPlace(cell: sizes.cell.width, gap: sizes.cellGap, count: xp.count, width: width)
            _place = State(initialValue: ScrollPosition(x: strip.offset(of: aim)))
            _cut = State(initialValue: Cut(isBefore: strip.offset(of: aim) > 1, isAfter: strip.offset(of: aim) < strip.furthest - 1))
        }

        private var strip: StripPlace { StripPlace(cell: sizes.cell.width, gap: sizes.cellGap, count: xp.count, width: width) }

        var body: some View {
            ScrollView(.horizontal) {
                // Not lazy: a lazy row guesses its length, and opens a little off the aim.
                HStack(spacing: sizes.cellGap) {
                    ForEach(1...max(1, xp.count), id: \.self) { count in
                        Button { log(count) } label: { cell(count) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("train.rep.\(count * step)")
                            .overlay(alignment: .top) {
                                marks(count)
                            }
                    }
                }
                .padding(.horizontal, sizes.cellGap)
                .padding(.top, sizes.stripTop)
            }
            .scrollIndicators(.hidden)
            .scrollPosition($place)
            .scrollTargetBehavior(StripSnap(strip: strip))
            // Sliding in, it brings the counts before the aim with it. The mask cuts it instead.
            .scrollClipDisabled()
            .offset(x: shift)
            .mask {
                HStack(spacing: 0) {
                    LinearGradient(colors: [.black.opacity(cut.isBefore ? 0 : 1), .black], startPoint: .leading, endPoint: .trailing).frame(width: 44)
                    Color.black
                    LinearGradient(colors: [.black, .black.opacity(cut.isAfter ? 0 : 1)], startPoint: .leading, endPoint: .trailing).frame(width: 44)
                }
            }
            .onScrollGeometryChange(for: Cut.self) { geometry in
                Cut(isBefore: geometry.contentOffset.x > 1,
                    isAfter: geometry.contentOffset.x + geometry.containerSize.width < geometry.contentSize.width - 1)
            } action: { _, now in cut = now }
        }

        /// Two markers may share a count, but never overlap the next tile.
        private func marks(_ count: Int) -> some View {
            let both = count == rook && count == record
            let size = both ? min(sizes.rosette.strip, (sizes.cell.width - 4) / 2) : sizes.rosette.strip
            let portrait = both ? size : min(sizes.stripTop * 2, size + 2)
            return HStack(spacing: 2) {
                if count == rook {
                    RookPortrait(size: portrait)
                        .background(Circle().fill(Color(hex: 0x2D1F2B)).padding(-1))
                        .accessibilityIdentifier("train.rep.\(count).rook")
                }
                if count == record {
                    RecordRosette(size: size)
                        .accessibilityIdentifier("train.rep.\(count * step).rosette")
                }
            }
            .offset(y: count == rook ? -portrait / 2 : -sizes.rosette.over)
            .allowsHitTesting(false)
        }

        private func cell(_ count: Int) -> some View {
            let isAim = count == aim
            let paid: Double? = if xp.indices.contains(count - 1), case .xp(let xp) = xp[count - 1] { xp } else { nil }
            return VStack(spacing: rook == nil ? -2 : 3) {
                Text(verbatim: "\(count * step)")
                    .font(IronroadStyle.gameFont(size: sizes.cellText))
                    .foregroundStyle(isAim ? IronroadStyle.figure : IronroadStyle.cream)
                    .frame(height: sizes.cellText)
                if let paid {
                    IronroadStyle.numberText(XPFormat.whole(paid), size: sizes.cellXP)
                        .font(IronroadStyle.gameFont(size: sizes.cellXP))
                        .foregroundStyle(IronroadStyle.muted)
                        .frame(height: sizes.cellXP + 2)
                }
            }
            .fixedSize()
            // Under its count a cell has its XP; without one the count is in the middle.
            .padding(.bottom, paid == nil ? 0 : sizes.cellFoot + (isAim ? sizes.aimLift : 0) + (rook == nil ? 0 : 3))
            .frame(width: sizes.cell.width, height: sizes.cell.height, alignment: paid == nil ? .center : .bottom)
            .background {
                let shape = RoundedRectangle(cornerRadius: sizes.cellCorner)
                shape.fill(TrainPalette.well)
                    .overlay { shape.strokeBorder(isAim ? IronroadStyle.figure : TrainPalette.wellEdge, lineWidth: isAim ? sizes.aimEdge : 1) }
            }
            .contentShape(Rectangle())
        }
    }
}

/// Where the strip stands with a cell in its middle, or as near as its ends let it.
struct StripPlace: Equatable {
    let cell: CGFloat, gap: CGFloat
    let count: Int
    let width: CGFloat

    private var pitch: CGFloat { cell + gap }
    private var length: CGFloat { CGFloat(count) * pitch + gap }
    var furthest: CGFloat { max(0, length - width) }

    func offset(of count: Int) -> CGFloat {
        min(max(0, gap + CGFloat(count - 1) * pitch + cell / 2 - width / 2), furthest)
    }

    /// The cell nearest the middle when the strip stands at `offset`.
    func nearest(_ offset: CGFloat) -> Int {
        min(max(1, Int(((offset + width / 2 - gap - cell / 2) / pitch).rounded()) + 1), max(1, count))
    }
}

private struct StripSnap: ScrollTargetBehavior {
    let strip: StripPlace

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        // At either end the last cells are whole already.
        let x = target.rect.minX
        guard x > 0, x < strip.furthest else { return }
        target.rect.origin.x = strip.offset(of: strip.nearest(x))
    }
}
