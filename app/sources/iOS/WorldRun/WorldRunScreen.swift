import Combine
import IronroadCore
import SwiftUI
import UIKit

/// Fifteen minutes of the closed world by itself, then the answer.
@available(iOS 27.0, *)
struct WorldRunScreen: View {
    let close: () -> Void

    @State private var run: WorldRun?
    @State private var battery = 100
    @State private var isCharging = false
    @State private var isLowPower = false
    @State private var last = WorldRunFiles.last
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            IronroadStyle.background.ignoresSafeArea()
            switch run?.step {
            case nil: opening
            case .preparing: said("Weighing the road...")
            case .playing, .askingBattery, .askingToLeave, .askingLowPower: playing
            case .finished(let record, let files): WorldRunResult(record: record, files: files, close: close)
            case .failed(let fault): said("The run could not go on. \(fault)")
            }
        }
        .containerIdentifier("phone.world-run")
        .task(id: run.map(ObjectIdentifier.init)) { await run?.play(batteryAtStart: battery) }
        .onChange(of: scenePhase, initial: true) { run?.turn(to: $1) }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in run?.memoryWarning() }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification)) { _ in look() }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: DispatchQueue.main)) { _ in look() }
        .onAppear {
            UIDevice.current.isBatteryMonitoringEnabled = true
            look()
            guess()
        }
        .onDisappear { UIDevice.current.isBatteryMonitoringEnabled = false }
    }

    private func look() {
        isCharging = WorldRunPhone.isCharging
        isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    /// An app is told the battery only to the nearest five.
    private func guess() {
        let level = UIDevice.current.batteryLevel
        if level >= 0 { battery = Int((level * 100).rounded()) }
    }

    // MARK: Before

    private var opening: some View {
        ScrollView { openingWords.frame(maxWidth: .infinity) }.scrollBounceBehavior(.basedOnSize)
    }

    private var openingWords: some View {
        VStack(alignment: .leading, spacing: 16) {
            words("WORLD TEST", size: 28)
            words("The closed world plays by itself for fifteen minutes, as heavy as it may ever be. Then it says whether this \(DeviceWords.kind) holds it.")
            words("It is a demo. Nothing of yours is used or changed.")
            words("1. Unplug the \(DeviceWords.kind) and turn Low Power Mode off.")
            words("2. Leave it on a table, unlocked, with the screen up.")
            words("3. After fifteen minutes it calls. It needs you for three small things and five more minutes.")
            WorldRunBattery(battery: $battery)
            if isCharging { words("Unplug it first.").foregroundStyle(IronroadStyle.rustBar) }
            if isLowPower { words("Turn Low Power Mode off first.").foregroundStyle(IronroadStyle.rustBar) }
            Button("START") { run = WorldRun(plan: WorldRunDoor.plan) }
                .buttonStyle(SettingsButtonStyle())
                .disabled(isCharging || isLowPower)
                .accessibilityIdentifier("phone.world-run.start")
            if let last, let limits = WorldRunFiles.limits {
                words("The last run: \(limits.answer(last.record)).")
                WorldRunSend(files: last.files)
            }
            Button("CLOSE", action: close).buttonStyle(SettingsButtonStyle(weight: .quiet))
                .accessibilityIdentifier("phone.world-run.close")
        }
        .frame(maxWidth: 560)
        .padding(20)
    }

    private func words(_ words: String, size: CGFloat = 18) -> some View {
        IronroadStyle.wordsText(words, size: size).foregroundStyle(IronroadStyle.cream).fixedSize(horizontal: false, vertical: true)
    }

    private func said(_ text: String) -> some View {
        VStack(spacing: 20) {
            words(text)
            Button("CLOSE", action: close).buttonStyle(SettingsButtonStyle(weight: .quiet))
        }
        .frame(maxWidth: 560)
        .padding(20)
    }

    // MARK: During

    /// The world in the same frame as in the game, so that as many points are
    /// drawn as there will be.
    @ViewBuilder
    private var playing: some View {
        if let run {
            GeometryReader { proxy in
                let style = ShellLayout.style(windowWidth: proxy.size.width, previous: nil)
                let size = style.frameSize(in: proxy.size)
                let well = ShellLayout.make(size: size, style: style, inFight: run.fight != nil, showsTrain: true, liveBarHeight: 0).well
                ZStack(alignment: .topLeading) {
                    world(run)
                        .frame(width: well.width, height: well.height)
                        .clipped()
                        .position(x: well.midX, y: well.midY)
                    if run.step == .playing {
                        HStack {
                            words(run.secondsLeft > 0 ? WorldRunPage.clock(Double(run.secondsLeft)) + " left" : "A moment more")
                            Spacer()
                            Button(action: close) { words("STOP").frame(minWidth: 60, minHeight: 44).contentShape(.rect) }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("phone.world-run.stop")
                        }
                        .padding(.horizontal, 12)
                    } else {
                        ask(run).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(width: size.width, height: size.height)
                .padding(.horizontal, style.margin)
                .onChange(of: well.size, initial: true) { run.show(size: $1) }
            }
        }
    }

    @ViewBuilder
    private func world(_ run: WorldRun) -> some View {
        if let stage = run.stage, let looks = run.looks {
            VistaView(
                region: .lowlands, music: WorldMusicMix(region: .lowlands), stop: run.stop,
                purse: VistaPurse(stop: run.stop, balance: 20, price: 1, reach: 20), stops: VistaStops(), looks: looks,
                idleDays: 0, pet: .endurance, isActive: run.isInFront,
                stage: stage, onTapRoad: { _ in }, onOpen: { _ in }
            )
            .id(run.part)
        } else if let fight = run.fight {
            WorldRunFight(fight: fight)
                .environment(\.travellerLooks, run.looks)
                // One that is over may still draw while it is taken down.
                .environment(\.onTravellerDrawn, { [fight] in if run.fight === fight { run.drawn($0) } })
                .id(ObjectIdentifier(fight))
        }
    }

    // MARK: What only a person can do

    private func ask(_ run: WorldRun) -> some View {
        VStack(spacing: 14) {
            switch run.step {
            case .askingBattery:
                words("What does the battery say now?")
                WorldRunBattery(battery: $battery)
                Button("THAT IS IT") { run.say(batteryAtEnd: battery) }
                    .buttonStyle(SettingsButtonStyle())
                    .accessibilityIdentifier("phone.world-run.battery")
            case .askingToLeave:
                words("Go to the Home Screen, count to ten, and come back.")
                    .accessibilityIdentifier("phone.world-run.ask-home")
            default:
                words("Turn Low Power Mode on, in Control Centre or in Settings. Then leave it on the table again.")
                    .accessibilityIdentifier("phone.world-run.ask-low-power")
            }
            Button("LEAVE THIS OUT") { run.leaveOut() }
                .buttonStyle(SettingsButtonStyle(weight: .quiet))
                .accessibilityIdentifier("phone.world-run.leave-out")
        }
        .padding(18)
        .frame(maxWidth: 420)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBronze, cornerRadius: 6, seed: 8_105)
        .padding(20)
    }
}

/// The demo fight, played by nobody.
private struct WorldRunFight: View {
    @ObservedObject var fight: PhoneFightCoordinator

    var body: some View {
        if let session = fight.session {
            FightScreen(session: session, play: { _ in }, setPrayer: { _, _ in }, endTurn: {}, flee: {})
        }
    }
}

/// The number at the top of the screen, which an app cannot read.
private struct WorldRunBattery: View {
    @Binding var battery: Int

    var body: some View {
        HStack {
            IronroadStyle.wordsText("Battery, as the screen says", size: 18)
            Spacer()
            step("−", by: -1, "less")
            IronroadStyle.numberText("\(battery)%", size: 24).frame(minWidth: 64)
            step("+", by: 1, "more")
        }
        .foregroundStyle(IronroadStyle.cream)
    }

    private func step(_ sign: String, by change: Int, _ name: String) -> some View {
        Button { battery = min(100, max(1, battery + change)) } label: {
            Text(sign).font(IronroadStyle.gameFont(size: 26)).frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityIdentifier("phone.world-run.battery.\(name)")
    }
}

/// The numbers and the page, to be sent on.
private struct WorldRunSend: View {
    let files: [URL]

    var body: some View {
        ShareLink(items: files) { Text("SEND THE RESULT") }
            .buttonStyle(SettingsButtonStyle())
            .accessibilityIdentifier("phone.world-run.send")
    }
}

/// Each limit, and whether it was kept.
private struct WorldRunResult: View {
    let record: WorldRunRecord
    let files: [URL]
    let close: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let limits = WorldRunFiles.limits {
                    IronroadStyle.wordsText(limits.answer(record), size: 28)
                        .foregroundStyle(limits.passes(record) ? IronroadStyle.progress : IronroadStyle.rustBar)
                        .accessibilityIdentifier("phone.world-run.answer")
                    ForEach(limits.refusals(record), id: \.self) { why in
                        IronroadStyle.wordsText(why, size: 18).foregroundStyle(IronroadStyle.rustBar)
                            .accessibilityIdentifier("phone.world-run.refusal")
                    }
                    if record.parts.contains(where: { $0.purpose == .lowPower }) {
                        IronroadStyle.wordsText("You can turn Low Power Mode off again.", size: 18)
                    }
                    WorldRunSend(files: files)
                    ForEach(limits.rows(record), id: \.limit.id) { row in
                        HStack(alignment: .firstTextBaseline) {
                            IronroadStyle.wordsText(row.limit.name, size: 17)
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                IronroadStyle.wordsText(row.verdict == .notMeasured ? row.verdict.rawValue : row.words, size: 17)
                                    .foregroundStyle(row.verdict == .passes ? IronroadStyle.progress : IronroadStyle.rustBar)
                                IronroadStyle.wordsText(row.limit.words, size: 14).foregroundStyle(IronroadStyle.muted)
                            }
                        }
                    }
                }
                Button("CLOSE", action: close).buttonStyle(SettingsButtonStyle(weight: .quiet))
                    .accessibilityIdentifier("phone.world-run.close")
            }
            .foregroundStyle(IronroadStyle.cream)
            .frame(maxWidth: 560)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
    }
}
