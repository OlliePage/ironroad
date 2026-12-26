import AuthenticationServices
import IronroadCore
import SwiftUI

// The screens that set the player up.

/// What went wrong with the last tap, above the button that caused it.
private struct FirstRunProblem: View {
    let message: String?

    var body: some View {
        if let message {
            FirstRunLine(message, size: 22, colour: IronroadStyle.decayText)
                .accessibilityIdentifier("phone.firstRun.problem")
        }
    }
}

/// Apple's own button, which its rules ask apps to use as it comes.
private struct AppleSignInButton: UIViewRepresentable {
    let action: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    func makeUIView(context: Context) -> ASAuthorizationAppleIDButton {
        let button = ASAuthorizationAppleIDButton(type: .signIn, style: .white)
        button.cornerRadius = 8
        button.accessibilityIdentifier = "phone.firstRun.apple"
        button.addTarget(context.coordinator, action: #selector(Coordinator.tapped), for: .touchUpInside)
        return button
    }

    func updateUIView(_ button: ASAuthorizationAppleIDButton, context: Context) {
        context.coordinator.action = action
    }

    @MainActor final class Coordinator: NSObject {
        var action: () -> Void
        init(action: @escaping () -> Void) { self.action = action }
        @objc func tapped() { action() }
    }
}

struct FirstRunSignInPage: View {
    let privacyPolicy: URL?
    let signIn: () async -> String?
    @State private var isAsking = false
    @State private var problem: String?

    var body: some View {
        FirstRunPage(spacing: 16) {
            Spacer(minLength: 0)
            FirstRunHeading(FirstRunCopy.signInTitle, size: 43)
            FirstRunLine(FirstRunCopy.signInLine, size: 23)
            FirstRunProblem(message: problem)
            AppleSignInButton(action: ask)
                .frame(maxWidth: 375).frame(height: 56)
                .padding(.top, 10)
                .disabled(isAsking)
            if let privacyPolicy {
                Link(destination: privacyPolicy) {
                    Text(FirstRunCopy.privacy)
                        .font(IronroadStyle.gameFont(size: 24)).underline()
                        .foregroundStyle(FirstRunPalette.line)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityIdentifier("phone.firstRun.privacy")
            }
        }
    }

    private func ask() {
        guard !isAsking else { return }
        isAsking = true
        problem = nil
        Task {
            problem = await signIn()
            isAsking = false
        }
    }
}

struct FirstRunWaitingPage: View {
    let words: [String]
    let signIn: () async -> String?
    @State private var isAsking = false
    @State private var problem: String?

    var body: some View {
        FirstRunPage(spacing: 18) {
            Spacer(minLength: 0)
            VStack(spacing: 14) {
                Text(FirstRunCopy.waitingTitle)
                    .font(IronroadStyle.gameFont(size: 32)).foregroundStyle(FirstRunPalette.title)
                VStack(spacing: 0) {
                    ForEach(words, id: \.self) { word in
                        Text(word.uppercased())
                            .font(IronroadStyle.gameFont(size: 62)).foregroundStyle(FirstRunPalette.ink)
                            .lineLimit(1).minimumScaleFactor(0.5)
                    }
                }
                .containerIdentifier("phone.firstRun.words")
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18).padding(.vertical, 26)
            .frame(maxWidth: .infinity)
            .background { LevelUpParchment() }
            FirstRunProblem(message: problem)
            ShareLink(item: FirstRunCopy.waitingMessage(words)) { Text(FirstRunCopy.waitingSend) }
                .buttonStyle(FirstRunButtonStyle())
                .accessibilityIdentifier("phone.firstRun.primary")
            FirstRunLine(FirstRunCopy.waitingLine, size: 22)
                .shadow(color: .black, radius: 4)
            FirstRunQuietButton(label: FirstRunCopy.waitingRetry, identifier: "let-in", action: ask)
                .disabled(isAsking)
        }
    }

    private func ask() {
        isAsking = true
        problem = nil
        Task {
            problem = await signIn()
            isAsking = false
        }
    }
}

struct FirstRunWeightPage: View {
    let save: (Double) async -> String?
    let next: () -> Void
    @State private var weight = FirstRunWeight()
    @Environment(\.firstRunIsShort) private var isShort
    @State private var isSaving = false
    @State private var problem: String?

    var body: some View {
        FirstRunPage(spacing: isShort ? 12 : 18) {
            FirstRunHeading(FirstRunCopy.weightTitle, size: 53)
            FirstRunLine(FirstRunCopy.weightLine, size: 30)
            Spacer(minLength: 0)
            VStack(spacing: isShort ? 16 : 26) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(weight.figure).font(IronroadStyle.gameFont(size: 88))
                        .accessibilityIdentifier("phone.firstRun.kilograms")
                    Text("kg").font(IronroadStyle.gameFont(size: 32))
                }
                .foregroundStyle(IronroadStyle.figure)
                Slider(value: Binding(get: { min(weight.kilograms, FirstRunWeight.sliderRange.upperBound) },
                                      set: { weight.set($0) }),
                       in: FirstRunWeight.sliderRange, step: FirstRunWeight.step)
                    .tint(IronroadStyle.figure)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("phone.firstRun.weight.slider")
                HStack(spacing: 14) {
                    Button { weight.lighter() } label: { Text("-") }
                        .disabled(!weight.canGoLighter)
                        .accessibilityIdentifier("phone.firstRun.weight.lighter")
                    Button { weight.heavier() } label: { Text("+") }
                        .disabled(!weight.canGoHeavier)
                        .accessibilityIdentifier("phone.firstRun.weight.heavier")
                }
                .buttonStyle(FirstRunButtonStyle(kind: .stone, size: 44, height: isShort ? 64 : 76))
            }
            .padding(.horizontal, 18).padding(.vertical, isShort ? 18 : 30)
            .firstRunCard()
            FirstRunLine(FirstRunCopy.weightWhy, size: 23, colour: FirstRunPalette.line)
            Spacer(minLength: 0)
            FirstRunProblem(message: problem)
            FirstRunPrimaryButton(FirstRunCopy.weightAction, action: keep)
                .disabled(isSaving)
        }
    }

    private func keep() {
        isSaving = true
        problem = nil
        Task {
            problem = await save(weight.kilograms)
            isSaving = false
            if problem == nil { next() }
        }
    }
}

struct FirstRunHevyPage: View {
    let connection: FirstRunHevyConnection?
    let connect: () async -> String?
    let refused: () -> Void
    let noPro: () -> Void
    let next: () -> Void
    @Environment(\.openURL) private var openURL
    @State private var isConnecting = false
    @State private var problem: String?

    var body: some View {
        FirstRunPage(spacing: 16) {
            FirstRunHeading(FirstRunCopy.hevyTitle)
            FirstRunLine(FirstRunCopy.hevyLine, size: 26)
            Spacer(minLength: 0)
            if let connection {
                connected(connection)
                Spacer(minLength: 0)
                FirstRunPrimaryButton(FirstRunCopy.goOn, action: next)
            } else {
                VStack(spacing: 14) {
                    step(1, FirstRunCopy.hevyOpen) {
                        small("OPEN", "hevy.open") { openURL(FirstRunServices.hevyKeyPage) }
                    }
                    step(2, FirstRunCopy.hevyMake) { EmptyView() }
                    step(3, FirstRunCopy.hevyPaste) {
                        small("PASTE", "hevy.paste", action: paste).disabled(isConnecting)
                    }
                }
                FirstRunProblem(message: problem)
                Spacer(minLength: 0)
                VStack(spacing: 4) {
                    FirstRunQuietButton(label: FirstRunCopy.hevyNoPro, identifier: "hevy.no-pro", action: noPro)
                    FirstRunQuietButton(label: FirstRunCopy.hevyRefusedLink, identifier: "hevy.refused", action: refused)
                }
            }
        }
    }

    private func paste() {
        isConnecting = true
        problem = nil
        Task {
            problem = await connect()
            isConnecting = false
        }
    }

    private func small(_ label: String, _ identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(label) }
            .buttonStyle(FirstRunButtonStyle(size: 22, height: 50))
            .frame(width: 96)
            .accessibilityIdentifier("phone.firstRun.\(identifier)")
    }

    private func step(_ number: Int, _ text: String, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 14) {
            Text("\(number)")
                .font(IronroadStyle.gameFont(size: 25)).foregroundStyle(IronroadStyle.figure)
                .frame(width: 40, height: 40)
                .background(IronroadStyle.skillStone)
                .overlay { Rectangle().strokeBorder(IronroadStyle.skillBevel, lineWidth: 2) }
            Text(text)
                .font(IronroadStyle.gameFont(size: 25)).foregroundStyle(IronroadStyle.cream)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            control()
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(minHeight: 84)
        .firstRunCard()
    }

    private func connected(_ connection: FirstRunHevyConnection) -> some View {
        VStack(spacing: 20) {
            Text(FirstRunCopy.hevyConnected)
                .font(IronroadStyle.gameFont(size: 32)).foregroundStyle(IronroadStyle.progress)
                .accessibilityIdentifier("phone.firstRun.hevy.connected")
            HStack(spacing: 14) {
                FirstRunBenchPress(size: 72).padding(2)
                    .background(IronroadStyle.well)
                    .overlay { Rectangle().strokeBorder(IronroadStyle.skillBevel, lineWidth: 2) }
                VStack(alignment: .leading, spacing: 6) {
                    Text(connection.title).font(IronroadStyle.gameFont(size: 24))
                        .foregroundStyle(IronroadStyle.cream).lineLimit(2)
                    Text(connection.day).font(IronroadStyle.gameFont(size: 23))
                        .foregroundStyle(FirstRunPalette.line)
                }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 30)
        .frame(maxWidth: .infinity)
        .firstRunCard(edge: IronroadStyle.progress)
    }
}

struct FirstRunKeyRefusedPage: View {
    let noPro: () -> Void
    let next: () -> Void

    /// A cross in the app's own pixels.
    private static let cross = [
        "##......##", "###....###", ".###..###.", "..######..", "...####...",
        "...####...", "..######..", ".###..###.", "###....###", "##......##",
    ]

    var body: some View {
        FirstRunPage {
            FirstRunHeading(FirstRunCopy.refusedTitle)
            Spacer(minLength: 0)
            VStack(spacing: 18) {
                Canvas { context, size in
                    let pixel = size.width / CGFloat(Self.cross[0].count)
                    for (y, row) in Self.cross.enumerated() {
                        for (x, cell) in row.enumerated() where cell == "#" {
                            context.fill(Path(CGRect(x: CGFloat(x) * pixel, y: CGFloat(y) * pixel,
                                                     width: pixel, height: pixel)), with: .color(IronroadStyle.decay))
                        }
                    }
                }
                .frame(width: 70, height: 70)
                FirstRunLine(FirstRunCopy.refusedLine, size: 27)
            }
            .padding(.horizontal, 18).padding(.vertical, 26)
            .firstRunCard(edge: IronroadStyle.decay)
            Spacer(minLength: 0)
            FirstRunPrimaryButton(FirstRunCopy.refusedAction, action: next)
            FirstRunQuietButton(label: FirstRunCopy.hevyNoPro, identifier: "hevy.no-pro", action: noPro)
        }
    }
}

struct FirstRunNoProPage: View {
    let back: () -> Void
    let next: () -> Void

    var body: some View {
        FirstRunPage {
            FirstRunHeading(FirstRunCopy.noProTitle)
            FirstRunLine(FirstRunCopy.noProLine)
            Spacer(minLength: 0)
            HStack(spacing: 14) {
                card(.chest, "Lifts", "Not yet", counts: false)
                card(.endurance, "Runs and rides", "Count now", counts: true)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            FirstRunPrimaryButton(FirstRunCopy.noProAction, action: next)
            FirstRunQuietButton(label: FirstRunCopy.noProBack, identifier: "hevy.back", action: back)
        }
    }

    private func card(_ skill: Skill, _ name: String, _ answer: String, counts: Bool) -> some View {
        VStack(spacing: 12) {
            SkillIcon(skill: skill).frame(width: 92, height: 92)
                .grayscale(counts ? 0 : 1).opacity(counts ? 1 : 0.5)
            FirstRunLine(name, size: 27)
            Spacer(minLength: 0)
            FirstRunLine(answer, size: 24, colour: counts ? IronroadStyle.progress : IronroadStyle.decayText)
        }
        .padding(.horizontal, 10).padding(.vertical, 20)
        .frame(maxHeight: .infinity)
        .firstRunCard(edge: counts ? IronroadStyle.progress : IronroadStyle.phoneBronze)
    }
}

struct FirstRunHealthPage: View {
    let turnOn: ([FirstRunHealthSource]) async -> Void
    let next: () -> Void
    @State private var choice = FirstRunHealthChoice(canWrite: true)
    @State private var isAsking = false

    var body: some View {
        FirstRunPage(spacing: 16) {
            FirstRunHeading(FirstRunCopy.healthTitle)
            FirstRunLine(FirstRunCopy.healthLine, size: 26)
            Spacer(minLength: 0)
            VStack(spacing: 12) {
                ForEach(FirstRunHealthSource.allCases, id: \.self) { row($0) }
            }
            Spacer(minLength: 0)
            FirstRunPrimaryButton(choice.chosen.isEmpty ? FirstRunCopy.healthSkip : FirstRunCopy.goOn, action: goOn)
                .disabled(isAsking)
        }
    }

    private func goOn() {
        let chosen = choice.orderedChosen
        guard !chosen.isEmpty else { return next() }
        isAsking = true
        Task {
            await turnOn(chosen)
            isAsking = false
            next()
        }
    }

    private func row(_ source: FirstRunHealthSource) -> some View {
        let isOn = choice.chosen.contains(source)
        return Button { choice.set(source, on: !isOn) } label: {
            HStack(spacing: 14) {
                picture(source).frame(width: 54, height: 54)
                VStack(alignment: .leading, spacing: 4) {
                    Text(FirstRunCopy.healthName(source))
                        .font(IronroadStyle.gameFont(size: 26)).foregroundStyle(IronroadStyle.cream)
                    Text(FirstRunCopy.healthGives(source))
                        .font(IronroadStyle.gameFont(size: 21)).foregroundStyle(FirstRunPalette.line)
                }
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
                FirstRunSwitch(isOn: isOn)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .frame(minHeight: 86)
            .firstRunCard(edge: isOn ? IronroadStyle.progress : IronroadStyle.phoneBronze)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.15), value: isOn)
        .accessibilityIdentifier("phone.firstRun.health.\(identifier(source)).\(isOn ? "on" : "off")")
    }

    private func identifier(_ source: FirstRunHealthSource) -> String {
        switch source {
        case .activity: "activity"
        case .mindful: "mindful"
        case .sleep: "sleep"
        case .weighIns: "weigh-ins"
        }
    }

    @ViewBuilder private func picture(_ source: FirstRunHealthSource) -> some View {
        switch source {
        case .activity: SkillIcon(skill: .endurance)
        case .mindful: SkillIcon(skill: .prayer)
        case .sleep: RecoverySleepMoonIcon()
        case .weighIns:
            Text("kg")
                .font(IronroadStyle.gameFont(size: 26)).foregroundStyle(IronroadStyle.figure)
                .frame(width: 54, height: 46)
                .background(IronroadStyle.skillStone)
                .overlay { Rectangle().strokeBorder(IronroadStyle.skillBevel, lineWidth: 2) }
        }
    }
}

/// A square switch in the app's own stone.
private struct FirstRunSwitch: View {
    let isOn: Bool

    var body: some View {
        Rectangle()
            .fill(isOn ? FirstRunPalette.switchOn : IronroadStyle.frame)
            .overlay { Rectangle().strokeBorder(FirstRunPalette.outline, lineWidth: 2) }
            .overlay(alignment: isOn ? .trailing : .leading) {
                Rectangle().fill(IronroadStyle.cream).frame(width: 24, height: 24).padding(4)
            }
            .frame(width: 60, height: 32)
    }
}

struct FirstRunAlertsPage: View {
    let turnOn: () async -> Void
    let next: () -> Void
    @State private var hasArrived = false
    @Environment(\.firstRunIsShort) private var isShort
    @State private var isAsking = false

    var body: some View {
        FirstRunPage(spacing: isShort ? 12 : 18) {
            FirstRunHeading(FirstRunCopy.alertsTitle)
            Spacer(minLength: 0)
            phone
            Spacer(minLength: 0)
            FirstRunPrimaryButton(FirstRunCopy.alertsAction) {
                isAsking = true
                Task {
                    await turnOn()
                    isAsking = false
                    next()
                }
            }
            .disabled(isAsking)
            FirstRunQuietButton(label: FirstRunCopy.notNow, identifier: "not-now", underlined: false, action: next)
        }
        .onAppear { hasArrived = true }
    }

    /// The top of a locked iPhone as the alert lands on it.
    private var phone: some View {
        VStack(spacing: 26) {
            Text("18:42").font(IronroadStyle.gameFont(size: 80)).foregroundStyle(IronroadStyle.cream)
            HStack(spacing: 11) {
                SkillIcon(skill: .chest).frame(width: 42, height: 42)
                VStack(alignment: .leading, spacing: 3) {
                    Text(FirstRunCopy.congratulations)
                        .font(IronroadStyle.gameFont(size: 21)).foregroundStyle(.white)
                    Text(FirstRunCopy.levelNow(Skill.chest.displayName, 18))
                        .font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.cream)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).padding(.vertical, 13)
            .background(Color(hex: 0x34322C), in: RoundedRectangle(cornerRadius: 18))
            .offset(y: hasArrived ? 0 : -60)
            .opacity(hasArrived ? 1 : 0)
            .animation(.easeOut(duration: 0.4).delay(0.3), value: hasArrived)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22).padding(.top, 44)
        .frame(maxWidth: 316, minHeight: isShort ? 270 : 330, maxHeight: 400)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 44, topTrailingRadius: 44)
                .fill(IronroadStyle.inset)
                .overlay {
                    UnevenRoundedRectangle(topLeadingRadius: 44, topTrailingRadius: 44)
                        .strokeBorder(IronroadStyle.frame, lineWidth: 8)
                }
        }
    }
}

struct FirstRunSessionPage: View {
    let session: FirstRunSession?
    let next: () -> Void

    var body: some View {
        FirstRunPage(spacing: 16) {
            if let session {
                FirstRunHeading(session.headline(now: Date()), size: 43)
                IronroadStyle.numberText("\(session.title), \(session.xp.formatted()) XP", size: 27)
                    .foregroundStyle(IronroadStyle.progress)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2), spacing: 10) {
                    ForEach(session.gains) { FirstRunSkillTile(gain: $0) }
                }
            }
            Spacer(minLength: 0)
            FirstRunPrimaryButton(FirstRunCopy.sessionAction, action: next)
        }
    }
}
