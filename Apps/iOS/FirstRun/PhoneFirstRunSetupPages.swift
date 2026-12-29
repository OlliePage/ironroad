import IronroadCore
import SwiftUI

// The screens that set the player up.

/// What went wrong with the last tap, above the button that caused it.
struct FirstRunProblem: View {
    let message: String?

    var body: some View {
        if let message {
            FirstRunLine(message, size: 22, colour: IronroadStyle.decayText)
                .accessibilityIdentifier("phone.firstRun.problem")
        }
    }
}

/// The other way in, for somebody who was given a code. Settings › Connection takes it.
struct FirstRunSetupCodeButton: View {
    let action: () -> Void

    var body: some View {
        FirstRunQuietButton(label: FirstRunCopy.setupCode, identifier: "setup-code", action: action)
    }
}

struct FirstRunSignInPage: View {
    let signIn: () async -> String?
    let useCode: () -> Void
    @State private var isAsking = false
    @State private var readsPrivacy = false
    @State private(set) var problem: String?

    var body: some View {
        if readsPrivacy {
            FirstRunPrivacyPage { readsPrivacy = false }
        } else {
            FirstRunEither { column } pad: { pad($0) }
        }
    }

    private var column: some View {
        FirstRunPage(spacing: 16) {
            Spacer(minLength: 0)
            FirstRunHeading(FirstRunCopy.signInTitle, size: 43)
            FirstRunLine(FirstRunCopy.signInLine, size: 23)
            FirstRunProblem(message: problem)
            apple(height: 56, width: 375)
                .padding(.top, 10)
            setupCode
            privacy
        }
    }

    func apple(height: CGFloat, width: CGFloat) -> some View {
        AppleSignInButton(identifier: "phone.firstRun.apple", action: ask)
            .frame(maxWidth: width).frame(height: height)
            .disabled(isAsking)
    }

    var setupCode: some View { FirstRunSetupCodeButton(action: useCode).disabled(isAsking) }

    var privacy: some View {
        FirstRunQuietButton(label: FirstRunCopy.privacy, identifier: "privacy") { readsPrivacy = true }.disabled(isAsking)
    }

    func ask() {
        guard !isAsking else { return }
        isAsking = true
        problem = nil
        Task {
            problem = await signIn()
            isAsking = false
        }
    }
}

/// What Ironroad keeps, for somebody who has not signed in yet. It takes the
/// screen's place, so the way back is the button and nothing has been lost.
struct FirstRunPrivacyPage: View {
    let back: () -> Void
    @Environment(\.firstRunArrangement) private var arrangement

    var body: some View {
        VStack(spacing: 12) {
            FirstRunHeading(SettingsPage.privacy.title, size: arrangement.either(43, pad: 60))
            ScrollView { PrivacyWords(size: arrangement.either(20, pad: 27)).padding(.vertical, 8) }
                .scrollIndicators(.hidden)
            FirstRunPrimaryButton(PrivacyCopy.back, action: back)
        }
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .padding(.bottom, 12)
        .frame(maxWidth: arrangement.either(520, pad: 760))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { IronroadStyle.background.opacity(0.9).ignoresSafeArea() }
        .containerIdentifier("phone.firstRun.privacy.page")
    }
}

struct FirstRunWaitingPage: View {
    let words: [String]
    let signIn: () async -> String?
    let useCode: () -> Void
    @State private var isAsking = false
    @State private(set) var problem: String?

    var body: some View { FirstRunEither { column } pad: { pad($0) } }

    private var column: some View {
        FirstRunPage(spacing: 18) {
            Spacer(minLength: 0)
            parchment(title: 32, word: 62, spacing: 14, edge: 26)
            FirstRunProblem(message: problem)
            send(.phone)
            FirstRunLine(FirstRunCopy.waitingLine, size: 22)
                .shadow(color: .black, radius: 4)
            VStack(spacing: 4) { waysOn }
        }
    }

    func parchment(title: CGFloat, word size: CGFloat, spacing: CGFloat, edge: CGFloat) -> some View {
        VStack(spacing: spacing) {
            Text(FirstRunCopy.waitingTitle)
                .font(IronroadStyle.gameFont(size: title)).foregroundStyle(FirstRunPalette.title)
            VStack(spacing: 0) {
                ForEach(words, id: \.self) { word in
                    Text(word.uppercased())
                        .font(IronroadStyle.gameFont(size: size)).foregroundStyle(FirstRunPalette.ink)
                        .lineLimit(1).minimumScaleFactor(0.5)
                }
            }
            .containerIdentifier("phone.firstRun.words")
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 18).padding(.vertical, edge)
        .frame(maxWidth: .infinity)
        .background { LevelUpParchment() }
    }

    func send(_ arrangement: FirstRunArrangement) -> some View {
        ShareLink(item: FirstRunCopy.waitingMessage(words)) { Text(FirstRunCopy.waitingSend) }
            .firstRunPrimary(arrangement)
    }

    @ViewBuilder var waysOn: some View {
        FirstRunQuietButton(label: FirstRunCopy.waitingRetry, identifier: "let-in", action: ask)
            .disabled(isAsking)
        FirstRunSetupCodeButton(action: useCode)
            .disabled(isAsking)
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

/// What everybody else will see the player as. It is asked once: whoever would
/// rather not is asked again when they open the list, and Settings has it too.
struct FirstRunNamePage: View {
    @Binding var typed: String?
    let suggested: String?
    let save: (String) async -> String?
    let next: () -> Void
    @Environment(\.firstRunIsShort) private var isShort
    @State private var isSaving = false
    @State private(set) var problem: String?

    private var words: String { typed ?? suggested ?? "" }

    var body: some View { FirstRunEither { column } pad: { pad($0) } }

    private var column: some View {
        FirstRunPage(spacing: isShort ? 12 : 18) {
            FirstRunHeading(FirstRunCopy.welcomeIn, size: 53)
            FirstRunLine(FirstRunCopy.nameLine, size: 30)
            // Near the top, clear of the keyboard.
            field(text: 34, height: 76).padding(.top, isShort ? 4 : 20)
            FirstRunLine(FirstRunCopy.nameWhy, size: 23, colour: FirstRunPalette.line)
            Spacer(minLength: 0)
            FirstRunProblem(message: problem)
            primary
            later
        }
    }

    func field(text: CGFloat, height: CGFloat) -> some View {
        TextField("", text: Binding(get: { words }, set: { typed = $0 }),
                  prompt: Text(FriendsCopy.yourName).foregroundStyle(IronroadStyle.muted))
            .font(IronroadStyle.gameFont(size: text))
            .foregroundStyle(IronroadStyle.figure)
            .tint(IronroadStyle.figure)
            .multilineTextAlignment(.center)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity).frame(height: height)
            .firstRunCard()
            .accessibilityIdentifier("phone.firstRun.name.field")
    }

    var primary: some View {
        FirstRunPrimaryButton(FirstRunCopy.thatsMe, action: keep)
            .disabled(isSaving || words.allSatisfy(\.isWhitespace))
    }

    var later: some View {
        FirstRunQuietButton(label: FirstRunCopy.nameLater, identifier: "name.not-now", action: next)
    }

    private func keep() {
        isSaving = true
        problem = nil
        Task {
            problem = await save(words)
            isSaving = false
            if problem == nil { next() }
        }
    }
}

struct FirstRunWeightPage: View {
    @Binding var weight: FirstRunWeight
    /// Nothing was asked before it, so it says the player is in.
    let isFirst: Bool
    let save: (Double) async -> String?
    let next: () -> Void
    @Environment(\.firstRunIsShort) private var isShort
    @State private var isSaving = false
    @State private(set) var problem: String?

    var body: some View { FirstRunEither { column } pad: { pad($0) } }

    private var column: some View {
        FirstRunPage(spacing: isShort ? 12 : 18) {
            if isFirst {
                FirstRunHeading(FirstRunCopy.welcomeIn, size: 53)
                FirstRunLine(FirstRunCopy.weightLine, size: 30)
            } else {
                FirstRunHeading(FirstRunCopy.weightLine)
            }
            Spacer(minLength: 0)
            card(spacing: isShort ? 16 : 26, figure: 88, unit: 32, sign: 44, button: isShort ? 64 : 76,
                 sides: 18, ends: isShort ? 18 : 30)
            FirstRunLine(FirstRunCopy.weightWhy, size: 23, colour: FirstRunPalette.line)
            Spacer(minLength: 0)
            FirstRunProblem(message: problem)
            primary
        }
    }

    var primary: some View {
        FirstRunPrimaryButton(FirstRunCopy.thatsMe, action: keep)
            .disabled(isSaving)
    }

    /// The figure, its slider and the two buttons. `arrows` lets a keyboard's
    /// left and right take half a kilo off or put it on.
    func card(spacing: CGFloat, figure: CGFloat, unit: CGFloat, sign: CGFloat, button: CGFloat,
              sides: CGFloat, ends: CGFloat, arrows: Bool = false) -> some View {
        VStack(spacing: spacing) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(weight.figure).font(IronroadStyle.gameFont(size: figure))
                    .accessibilityIdentifier("phone.firstRun.kilograms")
                Text("kg").font(IronroadStyle.gameFont(size: unit))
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
                    .keyboardShortcut(arrows ? KeyboardShortcut(.leftArrow, modifiers: []) : nil)
                    .disabled(!weight.canGoLighter)
                    .accessibilityIdentifier("phone.firstRun.weight.lighter")
                Button { weight.heavier() } label: { Text("+") }
                    .keyboardShortcut(arrows ? KeyboardShortcut(.rightArrow, modifiers: []) : nil)
                    .disabled(!weight.canGoHeavier)
                    .accessibilityIdentifier("phone.firstRun.weight.heavier")
            }
            .buttonStyle(FirstRunButtonStyle(kind: .stone, size: sign, height: button))
        }
        .padding(.horizontal, sides).padding(.vertical, ends)
        .firstRunCard()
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
    /// Takes a key dropped on the last step, or the one just copied.
    let connect: (String?) async -> String?
    let refused: () -> Void
    let noPro: () -> Void
    let next: () -> Void
    @Environment(\.openURL) private var openURL
    @State private var isConnecting = false
    @State private(set) var problem: String?

    var body: some View { FirstRunEither { column } pad: { pad($0) } }

    private var column: some View {
        FirstRunPage(spacing: 16) {
            FirstRunHeading(FirstRunCopy.hevyTitle)
            FirstRunLine(FirstRunCopy.hevyLine, size: 26)
            Spacer(minLength: 0)
            if let connection {
                connected(connection)
                Spacer(minLength: 0)
                FirstRunPrimaryButton(FirstRunCopy.goOn, action: next)
            } else {
                steps(.phone)
                FirstRunProblem(message: problem)
                Spacer(minLength: 0)
                VStack(spacing: 4) { waysOff }
            }
        }
    }

    @ViewBuilder var waysOff: some View {
        FirstRunQuietButton(label: FirstRunCopy.hevyNoPro, identifier: "hevy.no-pro", action: noPro)
        FirstRunQuietButton(label: FirstRunCopy.hevyRefusedLink, identifier: "hevy.refused", action: refused)
    }

    func steps(_ arrangement: FirstRunArrangement) -> some View {
        VStack(spacing: 14) {
            step(1, FirstRunCopy.hevyOpen, arrangement) {
                small("OPEN", "hevy.open", arrangement) { openURL(FirstRunServices.hevyKeyPage) }
            }
            step(2, FirstRunCopy.hevyMake, arrangement) { EmptyView() }
            step(3, FirstRunCopy.hevyPaste, arrangement) {
                small("PASTE", "hevy.paste", arrangement) { send(nil) }.disabled(isConnecting)
            }
            .firstRunTakesKey(arrangement, send)
        }
    }

    func send(_ dropped: String?) {
        guard !isConnecting else { return }
        isConnecting = true
        problem = nil
        Task {
            problem = await connect(dropped)
            isConnecting = false
        }
    }

    private func small(_ label: String, _ identifier: String, _ arrangement: FirstRunArrangement,
                       action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(label) }
            .buttonStyle(FirstRunButtonStyle(size: arrangement.either(22, pad: 27), height: arrangement.either(50, pad: 58)))
            .frame(width: arrangement.either(96, pad: 114))
            .accessibilityIdentifier("phone.firstRun.\(identifier)")
    }

    private func step(_ number: Int, _ text: String, _ arrangement: FirstRunArrangement,
                      @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 14) {
            Text("\(number)")
                .font(IronroadStyle.gameFont(size: arrangement.either(25, pad: 33))).foregroundStyle(IronroadStyle.figure)
                .frame(width: arrangement.either(40, pad: 54), height: arrangement.either(40, pad: 54))
                .background(IronroadStyle.skillStone)
                .overlay { Rectangle().strokeBorder(IronroadStyle.skillBevel, lineWidth: 2) }
            Text(text)
                .font(IronroadStyle.gameFont(size: arrangement.either(25, pad: 31))).foregroundStyle(IronroadStyle.cream)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            control()
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(minHeight: arrangement.either(84, pad: 112))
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

    var body: some View { FirstRunEither { column } pad: { pad($0) } }

    /// A cross in the app's own pixels.
    private static let cross = [
        "##......##", "###....###", ".###..###.", "..######..", "...####...",
        "...####...", "..######..", ".###..###.", "###....###", "##......##",
    ]

    func cross(size: CGFloat) -> some View {
        Canvas { context, size in
            let pixel = size.width / CGFloat(Self.cross[0].count)
            for (y, row) in Self.cross.enumerated() {
                for (x, cell) in row.enumerated() where cell == "#" {
                    context.fill(Path(CGRect(x: CGFloat(x) * pixel, y: CGFloat(y) * pixel,
                                             width: pixel, height: pixel)), with: .color(IronroadStyle.decay))
                }
            }
        }
        .frame(width: size, height: size)
    }

    var wayOff: some View {
        FirstRunQuietButton(label: FirstRunCopy.hevyNoPro, identifier: "hevy.no-pro", action: noPro)
    }

    private var column: some View {
        FirstRunPage {
            FirstRunHeading(FirstRunCopy.refusedTitle)
            Spacer(minLength: 0)
            VStack(spacing: 18) {
                cross(size: 70)
                FirstRunLine(FirstRunCopy.refusedLine, size: 27)
            }
            .padding(.horizontal, 18).padding(.vertical, 26)
            .firstRunCard(edge: IronroadStyle.decay)
            Spacer(minLength: 0)
            FirstRunPrimaryButton(FirstRunCopy.refusedAction, action: next)
            wayOff
        }
    }
}

struct FirstRunNoProPage: View {
    let back: () -> Void
    let next: () -> Void

    var body: some View { FirstRunEither { column } pad: { pad($0) } }

    private var column: some View {
        FirstRunPage {
            FirstRunHeading(FirstRunCopy.noProTitle)
            FirstRunLine(FirstRunCopy.noProLine)
            Spacer(minLength: 0)
            HStack(spacing: 14) {
                cards { skill, name, answer, counts in
                    VStack(spacing: 12) {
                        icon(skill, counts: counts, size: 92)
                        FirstRunLine(name, size: 27)
                        Spacer(minLength: 0)
                        FirstRunLine(answer, size: 24, colour: colour(counts))
                    }
                    .padding(.horizontal, 10).padding(.vertical, 20)
                    .frame(maxHeight: .infinity)
                    .firstRunCard(edge: edge(counts))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            FirstRunPrimaryButton(FirstRunCopy.noProAction, action: next)
            wayBack
        }
    }

    var wayBack: some View {
        FirstRunQuietButton(label: FirstRunCopy.noProBack, identifier: "hevy.back", action: back)
    }

    /// What waits for Hevy Pro, then what does not.
    @ViewBuilder func cards(@ViewBuilder _ card: (Skill, String, String, Bool) -> some View) -> some View {
        card(.chest, "Lifts", "Not yet", false)
        card(.endurance, "Runs and rides", "Count now", true)
    }

    func icon(_ skill: Skill, counts: Bool, size: CGFloat) -> some View {
        SkillIcon(skill: skill).frame(width: size, height: size)
            .grayscale(counts ? 0 : 1).opacity(counts ? 1 : 0.5)
    }

    func colour(_ counts: Bool) -> Color { counts ? IronroadStyle.progress : IronroadStyle.decayText }
    func edge(_ counts: Bool) -> Color { counts ? IronroadStyle.progress : IronroadStyle.phoneBronze }
}

struct FirstRunHealthPage: View {
    @Binding var choice: FirstRunHealthChoice
    let turnOn: ([FirstRunHealthSource]) async -> Void
    let next: () -> Void
    @State private var isAsking = false

    var body: some View { FirstRunEither { column } pad: { pad($0) } }

    private var column: some View {
        FirstRunPage(spacing: 16) {
            FirstRunHeading(FirstRunCopy.healthTitle)
            FirstRunLine(FirstRunCopy.healthLine, size: 26)
            Spacer(minLength: 0)
            VStack(spacing: 12) {
                ForEach(FirstRunHealthSource.allCases, id: \.self) { row($0) }
            }
            Spacer(minLength: 0)
            primary
        }
    }

    var primary: some View {
        FirstRunPrimaryButton(choice.chosen.isEmpty ? FirstRunCopy.healthSkip : FirstRunCopy.goOn, action: goOn)
            .disabled(isAsking)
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
        card(source) { isOn in
            HStack(spacing: 14) {
                picture(source, size: 54)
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
        }
    }

    /// One source's card, which turns it on and off wherever it is tapped.
    func card(_ source: FirstRunHealthSource, @ViewBuilder label: (Bool) -> some View) -> some View {
        let isOn = choice.chosen.contains(source)
        return Button { choice.set(source, on: !isOn) } label: {
            label(isOn)
                .firstRunCard(edge: isOn ? IronroadStyle.progress : IronroadStyle.phoneBronze)
                .contentShape(Rectangle())
                .padHover(cornerRadius: 6)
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

    func picture(_ source: FirstRunHealthSource, size: CGFloat) -> some View {
        Group {
            switch source {
            case .activity: SkillIcon(skill: .endurance)
            case .mindful: SkillIcon(skill: .prayer)
            case .sleep: RecoverySleepMoonIcon()
            case .weighIns:
                Text("kg")
                    .font(IronroadStyle.gameFont(size: size * 26 / 54)).foregroundStyle(IronroadStyle.figure)
                    .frame(width: size, height: size * 46 / 54)
                    .background(IronroadStyle.skillStone)
                    .overlay { Rectangle().strokeBorder(IronroadStyle.skillBevel, lineWidth: max(2, size / 36)) }
            }
        }
        .frame(width: size, height: size)
    }
}

/// A square switch in the app's own stone.
struct FirstRunSwitch: View {
    let isOn: Bool
    var height: CGFloat = 32

    var body: some View {
        Rectangle()
            .fill(isOn ? FirstRunPalette.switchOn : IronroadStyle.frame)
            .overlay { Rectangle().strokeBorder(FirstRunPalette.outline, lineWidth: 2) }
            .overlay(alignment: isOn ? .trailing : .leading) {
                Rectangle().fill(IronroadStyle.cream).frame(width: height * 0.75, height: height * 0.75)
                    .padding(height / 8)
            }
            .frame(width: height * 1.875, height: height)
    }
}

struct FirstRunAlertsPage: View {
    let turnOn: () async -> Void
    let next: () -> Void
    @State private var hasArrived = false
    @Environment(\.firstRunIsShort) private var isShort
    @State private var isAsking = false

    var body: some View {
        FirstRunEither { column } pad: { pad($0) }
            .onAppear { hasArrived = true }
    }

    private var column: some View {
        FirstRunPage(spacing: isShort ? 12 : 18) {
            FirstRunHeading(FirstRunCopy.alertsTitle)
            Spacer(minLength: 0)
            phone(clock: 80, spacing: 26, title: 21, line: 18, icon: 42, sides: 22, top: 44, corner: 44, rim: 8,
                  width: 316, heights: (isShort ? 270 : 330)...400)
            Spacer(minLength: 0)
            primary
            notNow
        }
    }

    var primary: some View {
        FirstRunPrimaryButton(FirstRunCopy.alertsAction) {
            isAsking = true
            Task {
                await turnOn()
                isAsking = false
                next()
            }
        }
        .disabled(isAsking)
    }

    var notNow: some View {
        FirstRunQuietButton(label: FirstRunCopy.notNow, identifier: "not-now", underlined: false, action: next)
    }

    /// The top of a locked iPhone as the alert lands on it. It stays an iPhone
    /// on an iPad too: that is what is in the gym bag.
    func phone(clock: CGFloat, spacing: CGFloat, title: CGFloat, line: CGFloat, icon: CGFloat,
               sides: CGFloat, top: CGFloat, corner: CGFloat, rim: CGFloat,
               width: CGFloat, heights: ClosedRange<CGFloat>) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: corner, topTrailingRadius: corner)
        return VStack(spacing: spacing) {
            Text("18:42").font(IronroadStyle.gameFont(size: clock)).foregroundStyle(IronroadStyle.cream)
            HStack(spacing: icon * 11 / 42) {
                SkillIcon(skill: .chest).frame(width: icon, height: icon)
                VStack(alignment: .leading, spacing: 3) {
                    Text(FirstRunCopy.congratulations)
                        .font(IronroadStyle.gameFont(size: title)).foregroundStyle(.white)
                    Text(FirstRunCopy.levelNow(Skill.chest.displayName, 18))
                        .font(IronroadStyle.gameFont(size: line)).foregroundStyle(IronroadStyle.cream)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, icon * 12 / 42).padding(.vertical, icon * 13 / 42)
            .background(Color(hex: 0x34322C), in: RoundedRectangle(cornerRadius: icon * 18 / 42))
            .offset(y: hasArrived ? 0 : -60)
            .opacity(hasArrived ? 1 : 0)
            .animation(.easeOut(duration: 0.4).delay(0.3), value: hasArrived)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, sides).padding(.top, top)
        .frame(maxWidth: width, minHeight: heights.lowerBound, maxHeight: heights.upperBound)
        .background {
            shape.fill(IronroadStyle.inset)
                .overlay { shape.strokeBorder(IronroadStyle.frame, lineWidth: rim) }
        }
    }
}

struct FirstRunSessionPage: View {
    let session: FirstRunSession?
    let next: () -> Void

    var body: some View { FirstRunEither { column } pad: { pad($0) } }

    private var column: some View {
        FirstRunPage(spacing: 16) {
            if let session {
                FirstRunHeading(session.headline(now: Date()), size: 43)
                total(session, size: 27)
                Spacer(minLength: 0)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2), spacing: 10) {
                    ForEach(session.gains) { FirstRunSkillTile(gain: $0) }
                }
            }
            Spacer(minLength: 0)
            FirstRunPrimaryButton(FirstRunCopy.sessionAction, action: next)
        }
    }

    func total(_ session: FirstRunSession, size: CGFloat) -> some View {
        IronroadStyle.numberText("\(session.title), \(session.xp.formatted()) XP", size: size)
            .foregroundStyle(IronroadStyle.progress)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }
}
