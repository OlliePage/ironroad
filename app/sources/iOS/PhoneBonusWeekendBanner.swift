import IronroadCore
import SwiftUI

/// Live server evidence only. The clock merely retires an expired banner;
/// it never predicts or starts an event.
struct PhoneBonusWeekendBanner: View {
    let weekend: BonusWeekend
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.shellLayout) private var shellLayout
    /// The gate grows no wider than this. Across a whole iPad only a few of its
    /// planks would show, larger than life.
    private static let pictureWidth: CGFloat = 460

    private func size(_ phone: CGFloat, _ pad: CGFloat) -> CGFloat { shellLayout.style == .pad ? pad : phone }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            if weekend.contains(timeline.date) {
                ZStack {
                    GeometryReader { proxy in
                        let isPart = shellLayout.style == .pad && proxy.size.width > Self.pictureWidth
                        Image("WorldClosedGate")
                            .resizable().scaledToFill()
                            .frame(width: isPart ? Self.pictureWidth : proxy.size.width, height: proxy.size.height, alignment: .bottom)
                            .clipped()
                            .mask { if isPart { Self.fadeIn } else { Rectangle() } }
                            .frame(width: proxy.size.width, alignment: .trailing)
                            .background(isPart ? IronroadStyle.phoneRail : .clear)
                        Color.black.opacity(0.66)
                        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: scenePhase != .active)) { frame in
                            LinearGradient(colors: [.clear, Color.white.opacity(0.12), .clear], startPoint: .leading, endPoint: .trailing)
                                .frame(width: proxy.size.width * 0.35)
                                .rotationEffect(.degrees(18))
                                .offset(x: shineOffset(width: proxy.size.width, at: frame.date))
                        }
                    }
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("IT’S HERE").font(IronroadStyle.font(.label, size: size(11, 15)))
                                .foregroundStyle(IronroadStyle.muted)
                            Text("BONUS WEEKEND").font(IronroadStyle.gameFont(size: 24))
                                .foregroundStyle(IronroadStyle.header)
                            Text("Every workout earns half again")
                                .font(IronroadStyle.font(.body, size: size(13, 16))).foregroundStyle(IronroadStyle.figure)
                            Text("Until \(weekend.endDescription(in: .current))")
                                .font(IronroadStyle.font(.label, size: size(10, 15))).foregroundStyle(IronroadStyle.muted)
                        }
                        Spacer(minLength: 0)
                        VStack(spacing: 2) {
                            Text("1.5×").font(IronroadStyle.gameFont(size: 25))
                            Text("XP").font(IronroadStyle.font(.label, size: size(12, 15)))
                        }
                        .foregroundStyle(IronroadStyle.header)
                        .frame(width: 66, height: 94)
                        .background(Color(red: 0.12, green: 0.24, blue: 0.33))
                        .clipShape(BonusWeekendPennant())
                        .overlay(BonusWeekendPennant().stroke(IronroadStyle.phoneBronze, lineWidth: 1.5))
                    }
                    .padding(16)
                }
                .frame(height: 158)
                .clipShape(RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(IronroadStyle.phoneBronze, lineWidth: 3))
                .overlay(RoundedRectangle(cornerRadius: 2).inset(by: 5).strokeBorder(IronroadStyle.phoneBronze.opacity(0.5), lineWidth: 1))
                .accessibilityIdentifier("phone.home.bonus-weekend")
            }
        }
    }
    private static let fadeIn = LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.35)],
                                               startPoint: .leading, endPoint: .trailing)

    private func shineOffset(width: CGFloat, at date: Date) -> CGFloat {
        let phase = date.timeIntervalSince(weekend.startsAt).truncatingRemainder(dividingBy: 12) / 12
        return width * (phase * 1.6 - 0.3)
    }
}
private struct BonusWeekendPennant: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: .zero); p.addLine(to: CGPoint(x: rect.maxX, y: 0))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - 12))
            p.addLine(to: CGPoint(x: 0, y: rect.maxY)); p.closeSubpath()
        }
    }
}
/// One reason a session paid more XP than its own: a bonus weekend or a comeback.
struct PhoneBonusWeekendReceiptLine: View {
    let bonus: SessionBonus
    /// Set where the page has a size of its own.
    var nameSize: CGFloat?
    @Environment(\.logLook) private var look

    var body: some View {
        HStack {
            Text(bonus.name.uppercased()).font(IronroadStyle.font(.label, size: nameSize ?? look.size(11, 15))).lineLimit(1)
            Spacer()
            Text(bonus.figure).font(IronroadStyle.gameFont(size: look.size(17, 18)))
        }
        .foregroundStyle(IronroadStyle.header)
        .padding(10)
        .stoneSurface(IronroadStyle.well, border: IronroadStyle.phoneBronze, cornerRadius: 4, seed: 3_398)
        .accessibilityIdentifier(bonus.kind == .weekend ? "phone.workout.bonus-weekend" : "phone.workout.comeback")
    }
}
