import IronroadCore
import SwiftUI

/// The map across a wide iPad with the figures in a column beside it: boards `PadRunMap`, `PadRowMap` and `PadRideMap`, and held
/// `PadRunGhost`. The map keeps its daylight while it is held.
struct PadTrainMap: View {
    let reading: RunReading
    let desk: RunDesk
    /// How much of the column the square and the switch stand on, from its top.
    let taken: CGFloat
    /// Who can be changed to while it is held.
    let offers: [GhostOffer]
    let ghost: (GhostOffer) -> Ghost?
    let actions: RunActions
    let race: RaceActions

    /// What is beside the map and beneath it, with the bronze between them.
    static let beside: CGFloat = 250, beneath: CGFloat = 87
    private static let bronze: CGFloat = 4
    /// Of the map, for whatever lies over it.
    nonisolated fileprivate static let space = "train.map"

    /// Where the ghost's buttons lie on the map, while they do.
    @State private var panel: CGRect?

    private var run: RunBody { reading.body }

    var body: some View {
        let page = RunNumbers(reading)
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                LiveMap(run: run, desk: desk, sizes: .pad, covered: run.clock.isPaused ? panel : nil)
                    .overlay(alignment: .top) {
                        LinearGradient(colors: [IronroadStyle.background.opacity(0.69), IronroadStyle.background.opacity(0)], startPoint: .top, endPoint: .bottom)
                            .frame(height: 44)
                    }
                    .overlay { if run.clock.isPaused { PadMapPanel(desk: desk, frame: $panel) { controls } } }
                    .containerIdentifier("train.run.map")
                IronroadStyle.phoneBronze.frame(height: Self.bronze)
                RunXPLine(page: page, size: 44, next: 30).padding(.horizontal, 40).frame(height: Self.beneath - Self.bronze)
            }
            .ignoresSafeArea()
            IronroadStyle.phoneBronze.frame(width: Self.bronze).ignoresSafeArea()
            column(page).frame(width: Self.beside - Self.bronze)
        }
    }

    private var controls: some View {
        let kit = JourneyKit.kit(for: run.activity)
        return TrainGhostControls(ghost: run.race?.race.ghost, kit: kit, offers: offers, isLarge: true, isOnMap: true, step: race.step,
                                  choose: { ghost($0).map(race.choose) }, stayAhead: { race.choose(.justAhead(kit: kit)) })
    }

    // MARK: - The column

    private func column(_ page: RunNumbers) -> some View {
        VStack(spacing: 0) {
            // A low window has less room, an iPad mini's among them, and the five bars give it up first. At 16 between them the drawn
            // bars were 2 points too tall for an iPad of 834.
            ViewThatFits(in: .vertical) {
                figures(page, gap: 14, bars: 84)
                figures(page, gap: 8, bars: 28)
                figures(page, gap: 8, bars: nil)
            }
            .padding(.bottom, 12)
            .frame(maxHeight: .infinity, alignment: .top)
            RunButtons(isPaused: run.clock.isPaused, height: 62, text: 26, gap: 12, isColumn: true, actions: actions)
        }
        .padding(.top, taken)
        .padding(.bottom, 4)
        .padding(.leading, 18)
        .padding(.trailing, 22)
    }

    private func figures(_ page: RunNumbers, gap: CGFloat, bars: CGFloat?) -> some View {
        VStack(spacing: gap) {
            lead(page).frame(height: 66)
            if let beats = page.beats {
                HStack(spacing: 8) {
                    // As large as it is drawn (`PadTrainRow`).
                    SkillIcon(skill: .conditioning).scaleEffect(1 / Skill.conditioning.iconScale).frame(width: 46, height: 46)
                    Spacer(minLength: 0)
                    RunBigFigure(words: beats, size: 58, id: "train.run.beats").foregroundStyle(IronroadStyle.cream)
                }
                .frame(height: 46)
            }
            if page.isTimed {
                if let far = page.distance { row(page.distanceHead, far, IronroadStyle.cream, "train.run.distance") }
            } else {
                row(page.paused == nil ? RunCopy.time : RunCopy.pausedHead, page.clock, IronroadStyle.cream, "train.run.clock")
            }
            if let pace = page.pace {
                row(JourneyKit.kit(for: run.activity).pace == .kilometresPerHour ? RunPanelCopy.speed : RunPanelCopy.pace, pace,
                    page.isFast ? IronroadStyle.progress : IronroadStyle.lagging, "train.run.pace")
            }
            if let bars, !page.zones.isEmpty { PadZoneBars(zones: page.zones, tall: bars, gap: 4, isBare: true) }
        }
    }

    /// The clock where a time was set, as on the other pages (`RunLead`).
    private func lead(_ page: RunNumbers) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 8) {
            RunBigFigure(words: page.isTimed ? page.clock : page.distance ?? "", size: 84, id: page.isTimed ? "train.run.clock" : "train.run.distance")
                .foregroundStyle(IronroadStyle.figure)
            Spacer(minLength: 0)
            if page.isTimed {
                if let whole = page.ofTime { RunOfTime(words: whole, size: 20) }
            } else {
                Text(page.distanceHead).font(IronroadStyle.gameFont(size: 26)).foregroundStyle(IronroadStyle.muted).fixedSize()
            }
        }
    }

    private func row(_ name: String, _ words: String, _ colour: Color, _ id: String) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 8) {
            Text(name).font(IronroadStyle.gameFont(size: 26)).foregroundStyle(IronroadStyle.muted).fixedSize()
            Spacer(minLength: 0)
            RunBigFigure(words: words, size: 46, id: id).foregroundStyle(colour)
        }
        .frame(height: 37)
    }
}

/// The ghost's buttons over the lower part of the map, or over the upper part while you stand where they would cover you.
private struct PadMapPanel<Buttons: View>: View {
    let desk: RunDesk
    @Binding var frame: CGRect?
    @ViewBuilder let buttons: Buttons

    var body: some View {
        GeometryReader { proxy in
            buttons
                .padding(12)
                .frame(width: 520)
                .background {
                    RoundedRectangle(cornerRadius: 14).fill(IronroadStyle.background.opacity(0.93)).strokeBorder(IronroadStyle.phoneBronze, lineWidth: 2)
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(PadTrainMap.space)) } action: { frame = $0 }
                .padding(.top, 60)
                .padding(.bottom, 25)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: covers(proxy.size) ? .top : .bottom)
                .coordinateSpace(.named(PadTrainMap.space))
        }
    }

    /// With the badge beside you, which is as high as you are.
    private func covers(_ size: CGSize) -> Bool {
        guard let page = desk.map.page, let you = desk.map.shown?.you else { return false }
        return page.point(you).y * Double(size.width) / 1_000 > Double(size.height) - 220
    }
}
