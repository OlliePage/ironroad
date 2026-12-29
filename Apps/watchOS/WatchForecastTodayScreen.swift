import IronroadCore
import SwiftUI

/// Board 8's Watch card, opened by tapping a planner nudge: today's planned
/// session, the skills it levels, its XP, and where Power stands and lands
/// next. It reads the same week forecast the iPhone shows; the server's
/// own switch decides whether there is one.
struct WatchForecastTodayScreen: View {
    @ObservedObject var settings: ConnectionSettings
    @State private var model: XPForecastWatchTodayModel?
    @State private var failed = false
    private let calendar = XPForecastCalendar(timeZone: .current)

    var body: some View {
        WatchMasterScreen(title: "Forecast") {
            if let model {
                session(model)
                power(model)
            } else {
                Text(failed ? "The forecast is unavailable." : "Working it out…")
                    .foregroundStyle(WatchMasterStyle.muted)
            }
        }
        .task(id: ReadRequestIdentity.current(settings).scope) { await load() }
        .accessibilityIdentifier("watch.forecast.today")
    }

    private func session(_ model: XPForecastWatchTodayModel) -> some View {
        WatchMasterPanel {
            Text(model.heading)
                .font(.system(size: 11, weight: .bold)).tracking(1.2)
                .foregroundStyle(WatchMasterStyle.muted)
            Text(model.title)
                .font(IronroadStyle.gameFont(size: 20)).foregroundStyle(WatchMasterStyle.gold)
                .lineLimit(1)
            if !model.levelUps.isEmpty {
                HStack(spacing: 8) {
                    ForEach(model.levelUps, id: \.skill) { up in
                        if let skill = Skill(rawValue: up.skill) {
                            VStack(spacing: 2) {
                                SkillIcon(skill: skill).frame(width: 26, height: 26)
                                Text("\(up.to)").font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.progress)
                            }
                        }
                    }
                }
            }
            if let xp = model.xp {
                Text(xp).font(IronroadStyle.gameFont(size: 17)).foregroundStyle(WatchMasterStyle.cream)
            }
        }
        .accessibilityIdentifier("watch.forecast.today.session")
    }

    private func power(_ model: XPForecastWatchTodayModel) -> some View {
        WatchMasterPanel {
            Text("POWER")
                .font(.system(size: 11, weight: .bold)).tracking(1.2)
                .foregroundStyle(WatchMasterStyle.muted)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(model.power)").font(IronroadStyle.gameFont(size: 24)).foregroundStyle(WatchMasterStyle.gold)
                if let next = model.nextPower {
                    Text(next).foregroundStyle(WatchMasterStyle.cream).lineLimit(1)
                }
            }
        }
        .accessibilityIdentifier("watch.forecast.today.power")
    }

    private func load() async {
        #if DEBUG
        if let demo = WatchForecastDemo.payload() {
            model = XPForecastWatchTodayModel(forecast: demo, now: WatchForecastDemo.now, calendar: WatchForecastDemo.calendar)
            return
        }
        #endif
        guard let configuration = settings.configuration,
              let first = calendar.week(containing: Date()).first,
              let last = calendar.week(containing: Date()).last else {
            failed = true
            return
        }
        let now = Date()
        do {
            let payload = try await SkillsAPIClient(baseURL: configuration.url, readKey: configuration.key)
                .xpForecast(from: first.start, to: calendar.end(of: last), timeZone: TimeZone.current.identifier, energy: nil)
            model = XPForecastWatchTodayModel(forecast: payload, now: now, calendar: calendar)
            failed = false
        } catch {
            failed = model == nil
        }
    }
}

/// Hands a tapped notice that has a page of its own from the app delegate,
/// outside the view tree, to the Watch app: a planner nudge opens the Today
/// card, and a visitor's arrival opens Challenges, which says who is here.
@MainActor
final class WatchNoticePageSelection: ObservableObject {
    static let shared = WatchNoticePageSelection()

    @Published private(set) var page: WatchOutcomeDestination?

    private init() {}

    func receive(_ page: WatchOutcomeDestination) { self.page = page }
    func clear() { page = nil }
}

#if DEBUG
/// The Today card without a server, for simulator captures:
/// `--ironroad-xp-forecast-demo` reads the iPhone demo's Monday 5 October
/// week (computed by the real engine), and `--ironroad-xp-forecast-nudge`
/// opens the card as a tapped planner nudge would.
enum WatchForecastDemo {
    static let calendar = XPForecastCalendar(timeZone: TimeZone(identifier: "Europe/London")!)
    static let now = ISO8601DateFormatter().date(from: "2026-10-05T06:00:00Z")!

    static var tapped: Bool {
        ProcessInfo.processInfo.arguments.contains { $0.hasPrefix("--ironroad-xp-forecast-nudge") }
    }

    static func payload() -> XPForecastPayload? {
        guard ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("--ironroad-xp-forecast-demo") }),
              let url = Bundle.main.url(forResource: "forecast-2026-10-04T23:00:00Z", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? APIJSONCoding.decode(XPForecastPayload.self, from: data)
    }
}
#endif
