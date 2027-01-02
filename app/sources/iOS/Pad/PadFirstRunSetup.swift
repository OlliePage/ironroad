import IronroadCore
import SwiftUI

// The screens that set the player up, on an iPad.

extension FirstRunSignInPage {
    func pad(_ arrangement: FirstRunArrangement) -> some View {
        FirstRunPadPage(step: .signIn, hanging: .init(picture: .gate(dim: 0.5, shade: 0.51))) { _ in
            EmptyView()
        } words: {
            FirstRunPadHeading(FirstRunCopy.signInTitle)
                .padding(.bottom, arrangement.size(28, atLeast: 16))
            FirstRunPadLine(FirstRunCopy.signInLine, size: arrangement.size(33, atLeast: 23))
            FirstRunPadProblem(message: problem)
        } foot: {
            FirstRunPadFoot {
                apple(height: arrangement.size(68, atLeast: 56), width: FirstRunArrangement.wordsWidth)
                    .background {
                        // Apple's button is not SwiftUI's, so it cannot take the Return key itself.
                        Button(action: ask) { Color.clear }
                            .keyboardShortcut(.defaultAction)
                            .opacity(0).allowsHitTesting(false)
                    }
            }
            help.padding(.top, 12)
            privacy
        }
    }
}

extension FirstRunWaitingPage {
    func pad(_ arrangement: FirstRunArrangement) -> some View {
        FirstRunPadPage(step: .waiting, hanging: .init(picture: .gate(dim: 0.35, shade: 0))) { _ in
            EmptyView()
        } words: {
            parchment(title: arrangement.size(42, atLeast: 32), word: arrangement.size(120, atLeast: 62),
                      spacing: arrangement.size(30, atLeast: 14), edge: arrangement.size(46, atLeast: 26))
            FirstRunPadProblem(message: problem)
        } foot: {
            FirstRunPadFoot { send(arrangement) }
            FirstRunPadLine(FirstRunCopy.waitingLine, size: arrangement.size(29, atLeast: 22))
                .shadow(color: .black, radius: 4)
                .padding(.top, 16)
            retry
                .padding(.top, 8)
        }
    }
}

extension FirstRunNamePage {
    func pad(_ arrangement: FirstRunArrangement) -> some View {
        FirstRunPadPage(step: .name, hanging: .init(picture: .road)) { _ in
            EmptyView()
        } words: {
            FirstRunPadHeading(FirstRunCopy.welcomeIn)
                .padding(.bottom, 8)
            FirstRunPadLine(FirstRunCopy.nameLine, size: arrangement.size(38, atLeast: 28))
                .padding(.bottom, arrangement.size(32, atLeast: 14))
            field(text: arrangement.size(44, atLeast: 32), height: arrangement.size(104, atLeast: 72))
                .padding(.bottom, arrangement.size(30, atLeast: 14))
            FirstRunPadLine(FirstRunCopy.nameWhy, size: arrangement.size(29, atLeast: 22), colour: FirstRunPalette.line)
            FirstRunPadProblem(message: problem)
        } foot: {
            FirstRunPadFoot { primary }
            later.padding(.top, 12)
        }
    }
}

extension FirstRunWeightPage {
    func pad(_ arrangement: FirstRunArrangement) -> some View {
        FirstRunPadPage(step: .weight, hanging: .init(picture: .road), gap: 0) { _ in
            EmptyView()
        } words: {
            FirstRunPadHeading(isFirst ? FirstRunCopy.welcomeIn : FirstRunCopy.weightLine)
                .padding(.bottom, isFirst ? 8 : arrangement.size(32, atLeast: 14))
            if isFirst {
                FirstRunPadLine(FirstRunCopy.weightLine, size: arrangement.size(38, atLeast: 28))
                    .padding(.bottom, arrangement.size(32, atLeast: 14))
            }
            card(spacing: arrangement.size(18, atLeast: 10), figure: arrangement.size(128, atLeast: 80),
                 unit: arrangement.size(44, atLeast: 32), sign: arrangement.size(50, atLeast: 44),
                 button: arrangement.size(84, atLeast: 60), sides: 24, ends: arrangement.size(25, atLeast: 14),
                 arrows: true)
                .padding(.bottom, arrangement.size(30, atLeast: 14))
            FirstRunPadLine(FirstRunCopy.weightWhy, size: arrangement.size(31, atLeast: 23), colour: FirstRunPalette.line)
            FirstRunPadProblem(message: problem)
        } foot: {
            FirstRunPadFoot { primary }
        }
    }
}

extension FirstRunHevyPage {
    func pad(_ arrangement: FirstRunArrangement) -> some View {
        FirstRunPadPage(step: .hevy, hanging: .init(edge: connection == nil ? IronroadStyle.phoneBronze : IronroadStyle.progress),
                        footShare: connection == nil ? 316.0 / 996 : FirstRunArrangement.footShare) { canvas in
            if let connection {
                VStack(spacing: 0) {
                    Text(FirstRunCopy.hevyConnected)
                        .font(IronroadStyle.gameFont(size: canvas(60, atLeast: 32))).foregroundStyle(IronroadStyle.progress)
                        .accessibilityIdentifier("phone.firstRun.hevy.connected")
                    FirstRunBenchPress(size: FirstRunArrangement.sprite(canvas(672)))
                        .padding(.vertical, canvas(6))
                    FirstRunPadLine(connection.title, size: canvas(50, atLeast: 24))
                        .padding(.horizontal, 24)
                    FirstRunPadLine(connection.whenDone, size: canvas(38, atLeast: 23), colour: FirstRunPalette.line)
                        .padding(.top, canvas(18))
                }
            } else {
                // Grey until lifts can reach the game.
                FirstRunBenchPress(size: FirstRunArrangement.sprite(canvas(672)))
                    .grayscale(1).opacity(0.6)
            }
        } words: {
            FirstRunPadHeading(FirstRunCopy.hevyTitle)
                .padding(.bottom, arrangement.size(20, atLeast: 10))
            FirstRunPadLine(FirstRunCopy.hevyLine, size: arrangement.size(35, atLeast: 26))
            if connection == nil {
                steps(arrangement)
                    .padding(.top, arrangement.size(50, atLeast: 20))
                FirstRunPadProblem(message: problem)
            }
        } foot: {
            if connection == nil {
                Color.clear.frame(height: arrangement.size(26, atLeast: 10))
                VStack(spacing: arrangement.size(12, atLeast: 4)) { waysOff }
            } else {
                FirstRunPadFoot { FirstRunPrimaryButton(FirstRunCopy.goOn, action: next) }
            }
        }
    }
}

extension View {
    /// Hevy can stand beside Ironroad on an iPad, so its key can be dragged
    /// across as well as copied.
    @ViewBuilder func firstRunTakesKey(_ arrangement: FirstRunArrangement, _ take: @escaping (String) -> Void) -> some View {
        if arrangement.kind == .column {
            self
        } else {
            dropDestination(for: String.self) { keys, _ in
                guard let key = keys.first else { return false }
                take(key)
                return true
            }
        }
    }
}

extension FirstRunKeyRefusedPage {
    func pad(_ arrangement: FirstRunArrangement) -> some View {
        FirstRunPadPage(step: .hevyRefused, hanging: .init(edge: IronroadStyle.decay)) { canvas in
            VStack(spacing: canvas(76)) {
                cross(size: FirstRunArrangement.sprite(canvas(380), step: 10))
                FirstRunPadLine(FirstRunCopy.refusedLine, size: canvas(48, atLeast: 27))
                    .frame(width: canvas(600, atLeast: 300))
            }
        } words: {
            FirstRunPadHeading(FirstRunCopy.refusedTitle)
        } foot: {
            FirstRunPadFoot { FirstRunPrimaryButton(FirstRunCopy.refusedAction, action: next) }
            wayOff.padding(.top, 12)
        }
    }
}

extension FirstRunNoProPage {
    func pad(_ arrangement: FirstRunArrangement) -> some View {
        FirstRunPadPage(step: .noHevyPro) { canvas in
            let layout = canvas.isWide ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(spacing: 14))
            layout {
                cards { skill, name in
                    VStack(spacing: canvas(16)) {
                        SkillIcon(skill: skill).frame(width: canvas(256), height: canvas(256))
                        FirstRunPadLine(name, size: canvas(44, atLeast: 27))
                        FirstRunPadLine(FirstRunCopy.noProCounts, size: canvas(36, atLeast: 24), colour: IronroadStyle.progress)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .firstRunCard(edge: IronroadStyle.progress)
                }
            }
            .padding(14)
        } words: {
            FirstRunPadHeading(FirstRunCopy.noProTitle)
                .padding(.bottom, arrangement.size(28, atLeast: 16))
            FirstRunPadLine(FirstRunCopy.noProLine, size: arrangement.size(33, atLeast: 25))
        } foot: {
            FirstRunPadFoot { FirstRunPrimaryButton(FirstRunCopy.noProAction, action: next) }
            wayBack.padding(.top, 12)
        }
    }
}

extension FirstRunHealthPage {
    func pad(_ arrangement: FirstRunArrangement) -> some View {
        FirstRunPadPage(step: .health) { canvas in
            Grid(horizontalSpacing: 14, verticalSpacing: 14) {
                GridRow { quarter(.activity, canvas); quarter(.mindful, canvas) }
                GridRow { quarter(.sleep, canvas); quarter(.weighIns, canvas) }
            }
            .padding(14)
        } words: {
            FirstRunPadHeading(FirstRunCopy.healthTitle)
                .padding(.bottom, arrangement.size(28, atLeast: 16))
            FirstRunPadLine(FirstRunCopy.healthLine, size: arrangement.size(35, atLeast: 26))
        } foot: {
            FirstRunPadFoot { primary }
        }
    }

    private func quarter(_ source: FirstRunHealthSource, _ canvas: FirstRunCanvas) -> some View {
        card(source) { isOn in
            VStack(spacing: 0) {
                // The stone plate has no clear edge of its own, as the drawn icons have.
                picture(source, size: canvas(source == .weighIns ? 176 : 192))
                    .frame(height: canvas(192))
                Text(FirstRunCopy.healthName(source))
                    .font(IronroadStyle.gameFont(size: canvas(40, atLeast: 26))).foregroundStyle(IronroadStyle.cream)
                    .padding(.top, canvas(18))
                Text(FirstRunCopy.healthGives(source))
                    .font(IronroadStyle.gameFont(size: canvas(30, atLeast: 21))).foregroundStyle(FirstRunPalette.line)
                    .padding(.top, canvas(10))
                FirstRunSwitch(isOn: isOn, height: canvas(56, atLeast: 32))
                    .padding(.top, canvas(26))
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

extension FirstRunAlertsPage {
    func pad(_ arrangement: FirstRunArrangement) -> some View {
        FirstRunPadPage(step: .alerts) { canvas in
            let rim = canvas(22)
            VStack(spacing: 0) {
                Color.clear.frame(height: canvas(150))
                phone(clock: canvas(184), spacing: canvas(64), title: canvas(42, atLeast: 21), line: canvas(34, atLeast: 18),
                      icon: canvas(96), sides: canvas(54), top: canvas(118), corner: canvas(52), rim: rim,
                      width: canvas(702), heights: 0...CGFloat.infinity)
                    // Its foot is out of sight below the frame.
                    .padding(.bottom, -rim)
            }
        } words: {
            FirstRunPadHeading(FirstRunCopy.alertsTitle)
        } foot: {
            FirstRunPadFoot { primary }
            notNow.padding(.top, 12)
        }
    }
}

extension FirstRunSessionPage {
    func pad(_ arrangement: FirstRunArrangement) -> some View {
        FirstRunPadPage(step: .firstSession, hanging: .init(picture: .gate(dim: 0.5, shade: 0.51))) { canvas in
            if let session { tiles(session.gains, canvas) }
        } words: {
            if let session {
                FirstRunPadHeading(session.headline(now: Date()))
                    .padding(.bottom, arrangement.size(28, atLeast: 16))
                total(session, size: arrangement.size(38, atLeast: 27))
                    .padding(.bottom, arrangement.size(28, atLeast: 16))
            } else {
                FirstRunPadHeading(FirstRunCopy.gateShutTitle, size: 72)
                    .padding(.bottom, arrangement.size(28, atLeast: 16))
            }
            FirstRunPadLine(FirstRunCopy.gateShutLine, size: arrangement.size(33, atLeast: 22))
        } foot: {
            FirstRunPadFoot { FirstRunPrimaryButton(FirstRunCopy.sessionAction, action: next) }
        }
    }

    /// Two columns, or one when there are too few to need them.
    private func tiles(_ gains: [FirstRunSession.SkillGain], _ canvas: FirstRunCanvas) -> some View {
        let columns = gains.count > 4 ? 2 : 1
        let gap: CGFloat = 14
        let rows = CGFloat((gains.count + columns - 1) / columns)
        let height = min(canvas(280), ((canvas.size.height - gap * (rows + 1)) / rows).rounded(.down))
        let width = (canvas.size.width - gap * CGFloat(columns + 1)) / CGFloat(columns)
        let scale = min(width / 356, height / 219)
        let measures = FirstRunSkillTile.Measures(
            icon: 144 * scale, name: max(19, 33 * scale), from: max(18, 32 * scale), to: max(27, 64 * scale),
            iconInset: CGSize(width: 14 * scale, height: 26 * scale), nameInset: CGSize(width: 18 * scale, height: 13 * scale),
            levelInset: CGSize(width: 18 * scale, height: 22 * scale), bar: 6, barInset: 10 * scale, height: height)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap), count: columns), spacing: gap) {
            ForEach(gains) { FirstRunSkillTile(gain: $0, measures: measures) }
        }
        .padding(.horizontal, gap)
    }
}

/// What went wrong, with room above it only when there is something to say.
private struct FirstRunPadProblem: View {
    let message: String?

    var body: some View {
        if message != nil { FirstRunProblem(message: message).padding(.top, 14) }
    }
}
