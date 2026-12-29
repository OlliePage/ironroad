import IronroadCore
import SwiftUI

/// The lamp ritual on an iPad's page: the lamp, its light and its words on the
/// stone plate, and all fifteen skills in view with it. `LampRitualPadLayout`
/// says where each part stands, so a turn or a resize only moves them.
extension PhoneLampRitualScreen {
    var padRitual: some View {
        GeometryReader { proxy in
            let layout = LampRitualPadLayout.make(size: proxy.size)
            ZStack(alignment: .topLeading) {
                PadLampStone(layout: layout)
                padMoment(layout)
                padSkillGrid(layout)
                ZStack {
                    if phase.revealOutcome == nil {
                        padHeader(layout).transition(.asymmetric(insertion: .opacity, removal: .identity))
                    }
                }
                .animation(.easeOut(duration: 0.4).delay(LampRitualStage.textDelay + 0.25), value: phase.revealOutcome == nil)
                if let notice = smallCelebration.current {
                    PhoneSmallCelebrationToast(notice: notice)
                        .frame(width: min(420, layout.frame.width - 24))
                        .position(x: layout.frame.midX, y: layout.header.maxY + 22)
                        .transition(.opacity)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
    }

    // MARK: The plate

    @ViewBuilder private func padMoment(_ layout: LampRitualPadLayout) -> some View {
        switch phase {
        case .choosing, .selected, .failed: padLamp(layout)
        case .applying, .revealing:
            if let outcome = phase.revealOutcome { reveal(outcome, pad: layout) }
        case .result(let outcome): result(outcome, pad: layout)
        }
    }

    private func padHeader(_ layout: LampRitualPadLayout) -> some View {
        HStack(alignment: .center) {
            Text(LampSpendPresentation.lampName(grade)).font(IronroadStyle.gameFont(size: 22))
                .lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 8)
            Button { leave() } label: {
                Text("Done").font(IronroadStyle.gameFont(size: PadPanes.Size.body)).frame(width: 74, height: 44)
                    .background(Capsule().fill(PhoneLampRitualPalette.doneFill))
                    .overlay(Capsule().stroke(PhoneLampRitualPalette.doneBorder, lineWidth: 1))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .padHover(cornerRadius: 22)
            .accessibilityIdentifier("phone.lamp.ritual.done")
        }
        .placed(layout.header)
    }

    private func padLamp(_ layout: LampRitualPadLayout) -> some View {
        ZStack(alignment: .topLeading) {
            PhoneLampRitualHero(grade: grade, holdProgress: holdProgress, scale: layout.lampScale)
                .placed(layout.lamp)
            Group {
                if case .failed(let failure) = phase {
                    PadLampFailure(failure: failure, isWorking: book.isSpending, checkResult: checkResult,
                                   reloadRecovery: reloadRecovery, tryAgain: tryAgain)
                        .transition(.opacity)
                } else if let option = options.first(where: { $0.skill == selectedSkill }) {
                    PadLampPanel(option: option, bar: bar(option), grade: grade, quantity: quantity, isRoomy: layout.isRoomy,
                                 onSubmit: { submit(option) }, onProgress: { holdProgress = $0 })
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else {
                    padQuestion(layout)
                }
            }
            .frame(width: layout.words.width, height: layout.words.height, alignment: .bottom)
            .position(x: layout.words.midX, y: layout.words.midY)
            if !phase.hasFailed { padChips(layout).placed(layout.chips) }
        }
        .animation(.easeOut(duration: 0.22), value: selectedSkill)
    }

    private func padQuestion(_ layout: LampRitualPadLayout) -> some View {
        VStack(spacing: 14) {
            Text(LampRitualCopy.prompt).font(IronroadStyle.gameFont(size: layout.isRoomy ? 27 : 23))
                .lineLimit(1).minimumScaleFactor(0.8)
            Text(LampRitualCopy.promptDetail(quantity: quantity)).font(IronroadStyle.gameFont(size: PadPanes.Size.small))
                .foregroundStyle(IronroadStyle.muted)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func padChips(_ layout: LampRitualPadLayout) -> some View {
        // With "More" open there is a fifth thing on the line, and a mini's plate is narrow without it.
        let isTight = layout.chips.width < (showsMore ? 350 : 280)
        return HStack(spacing: isTight ? 6 : 9) {
            ForEach(LampRitualQuantity.chips(held: held), id: \.self) { count in
                PadLampChip(title: "×\(count)", isChosen: quantity == count && !showsMore, minWidth: isTight ? 44 : 56) {
                    quantity = count; showsMore = false
                }
                .accessibilityIdentifier("phone.lamp.ritual.quantity.\(count)")
            }
            if LampRitualQuantity.offersMore(held: held), let range = LampSpendPresentation.quantityRange(held: held) {
                if showsMore {
                    PadLampCount(quantity: $session.quantity, range: 4...range.upperBound)
                } else {
                    PadLampChip(title: LampRitualCopy.more, isChosen: false, minWidth: isTight ? 44 : 56) { quantity = 4; showsMore = true }
                        .accessibilityIdentifier("phone.lamp.ritual.quantity.more")
                }
            }
        }
    }

    // MARK: The skills

    private func padSkillGrid(_ layout: LampRitualPadLayout) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(padSkills.enumerated()), id: \.element.id) { index, skill in
                PadLampTile(skill: skill, size: layout.tile) { phase = LampRitualFlow.reduce(phase, .select(skill.id)) }
                    .placed(layout.tileFrame(index))
            }
            if !levelsAreLive, phase.isChoosing {
                padLevels(layout).position(x: layout.grid.midX, y: layout.grid.midY)
            }
        }
        .animation(.easeOut(duration: 0.22), value: selectedSkill)
        // The light plays behind the skills, and a tap anywhere on it moves on.
        .allowsHitTesting(phase.isChoosing)
    }

    /// The skills as they stand now. From the hold to the end of the light the
    /// chosen one keeps the level it had, so the new one comes with the result.
    private var padSkills: [PadLampSkill] {
        let live = levelsAreLive
        let all = LampSpendPresentation.options(grade: grade, quantity: quantity, totalXPBySkill: totals)
        func now(_ option: LampSpendPresentation.SkillOption) -> LampRitualBar? {
            totals[option.skill].map { LampRitualBar.preview(totalXP: $0, outcome: nil) }
        }
        return all.map { option in
            switch phase {
            case .choosing, .selected:
                let isChosen = selectedSkill == option.skill
                return PadLampSkill(id: option.skill, level: option.level, bar: live ? bar(option) : now(option), isChosen: isChosen,
                                    // What cannot be chosen is dimmed once more by its own button.
                                    opacity: !live ? 0.6 : selectedSkill != nil && !isChosen ? 0.34 : option.isAvailable ? 1 : 0.5,
                                    canChoose: live && option.takesSome)
            case .applying(let outcome, _), .revealing(let outcome):
                let isChosen = outcome.skill == option.skill
                return PadLampSkill(id: option.skill, level: isChosen ? outcome.levelBefore : option.level,
                                    bar: isChosen ? revealBar : now(option), isChosen: isChosen, opacity: isChosen ? 1 : 0.34)
            case .result(let outcome):
                let isChosen = outcome.skill == option.skill
                return PadLampSkill(id: option.skill, level: isChosen && !live ? outcome.levelAfter : option.level,
                                    bar: isChosen && !live ? nil : now(option), isChosen: isChosen, opacity: isChosen ? 1 : 0.34)
            case .failed:
                return PadLampSkill(id: option.skill, level: option.level, bar: now(option), isChosen: false, opacity: 0.34)
            }
        }
    }

    private func padLevels(_ layout: LampRitualPadLayout) -> some View {
        VStack(spacing: 14) {
            if levelsAreComing {
                ProgressView(LampSpendPresentation.levelsLoading).tint(IronroadStyle.figure)
                    .accessibilityIdentifier("phone.lamp.loading")
            } else {
                Text(LampSpendPresentation.levelsUnavailable).lineSpacing(4).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button(LampSpendPresentation.retryLevels) { Task { await skills.refresh() } }
                    .buttonStyle(PhoneLampRitualSecondaryButtonStyle())
                    .frame(width: 200)
                    .padHover(cornerRadius: 26)
                    .accessibilityIdentifier("pad.lamp.levels.retry")
            }
        }
        .font(IronroadStyle.gameFont(size: PadPanes.Size.body)).foregroundStyle(IronroadStyle.cream)
        .padding(22)
        .frame(maxWidth: levelsAreComing ? nil : min(450, layout.grid.width - 24))
        .lampRitualPanel(cornerRadius: 12)
    }

    private var levelsAreComing: Bool {
        #if DEBUG
        if let review = session.reviewLevels { return review == .loading }
        #endif
        return skills.isLoading || skills.errorMessage == nil
    }
}

extension LampRitualPhase {
    var isChoosing: Bool {
        switch self {
        case .choosing, .selected: true
        case .applying, .revealing, .result, .failed: false
        }
    }
    var hasFailed: Bool { if case .failed = self { true } else { false } }
}

// MARK: - The stone

/// The stone plate at its own proportions. Where the plate is shorter than the
/// picture, the picture's foot is laid over its head: they meet in the dark
/// middle, so the painted frame stays whole and no stone is stretched.
struct PadLampStone: View {
    static let cornerRadius: CGFloat = 5
    let layout: LampRitualPadLayout

    var body: some View {
        let plate = layout.plate, art = layout.artSize
        let meeting = plate.height * 0.62
        ZStack(alignment: .topLeading) {
            stone.offset(y: -layout.artTrim)
            if layout.artOverlaps {
                stone.offset(y: plate.height + layout.artTrim - art.height)
                    .frame(width: plate.width, height: plate.height, alignment: .topLeading)
                    .mask {
                        LinearGradient(stops: [.init(color: .clear, location: (meeting - 40) / plate.height),
                                               .init(color: .black, location: (meeting + 40) / plate.height)],
                                       startPoint: .top, endPoint: .bottom)
                    }
            }
            // The words and the skills read against the shade, as on iPhone.
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: PhoneLampRitualPalette.lowerShade, location: 0.16)],
                           startPoint: .top, endPoint: .bottom)
                .frame(width: layout.frame.width, height: max(0, layout.frame.maxY - layout.lamp.midY))
                .offset(x: layout.frame.minX - plate.minX, y: layout.lamp.midY - plate.minY)
        }
        .frame(width: plate.width, height: plate.height, alignment: .topLeading)
        .background(PhoneLampRitualPalette.screen)
        .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius))
        .placed(plate)
        .allowsHitTesting(false)
    }

    private var stone: some View {
        Image("LampRitualStone").resizable().frame(width: layout.artSize.width, height: layout.artSize.height)
    }
}

// MARK: - A skill

struct PadLampSkill: Identifiable {
    let id: Skill
    let level: Int?
    /// Nil while there is nothing true to draw.
    let bar: LampRitualBar?
    let isChosen: Bool
    let opacity: Double
    var canChoose = true
}

/// A skill under the lamp. A tall tile has its parts one above another; a
/// squarer one has them where the iPhone's has.
struct PadLampTile: View {
    let skill: PadLampSkill
    let size: CGSize
    let choose: () -> Void

    private var isTall: Bool { size.height >= size.width * 1.3 && size.height >= 160 }

    var body: some View {
        Button(action: choose) {
            Group { if isTall { tall } else { square } }
                .frame(width: size.width, height: size.height)
                .contentShape(Rectangle())
                .lampRitualPanel(selected: skill.isChosen)
                .overlay(alignment: .topTrailing) {
                    if let bar = skill.bar, bar.crossesLevel { levelUp(bar.regained).offset(x: -4, y: -LampRitualPadLayout.proud) }
                }
                .opacity(skill.opacity)
        }
        .buttonStyle(.plain)
        .padHover()
        .hoverEffectDisabled(!skill.canChoose)
        .disabled(!skill.canChoose)
        .accessibilityIdentifier("phone.lamp.ritual.skill.\(skill.id.rawValue)")
    }

    private var tall: some View {
        let icon = min(96, size.width * 0.66, size.height * 0.36)
        return VStack(spacing: 0) {
            name(18)
            Spacer(minLength: 2)
            SkillIcon(skill: skill.id).frame(width: icon, height: icon)
            Spacer(minLength: 2)
            level(min(36, size.height * 0.16))
            Spacer(minLength: 2)
            bar(7)
        }
        .padding(.horizontal, 12).padding(.top, size.height >= 240 ? 14 : 12).padding(.bottom, size.height >= 240 ? 16 : 12)
    }

    private var square: some View {
        let icon = min(size.width * 0.46, size.height - 54)
        return VStack(spacing: 0) {
            name(size.width >= 130 ? 18 : 16).padding(.horizontal, 6)
            Spacer(minLength: 2)
            HStack(spacing: 2) {
                SkillIcon(skill: skill.id).frame(width: icon, height: icon)
                Spacer(minLength: 0)
                level(min(34, size.width * 0.24))
            }
            .padding(.horizontal, size.width >= 130 ? 14 : 9)
            Spacer(minLength: 2)
            bar(6).padding(.horizontal, size.width >= 130 ? 12 : 9)
        }
        // The LEVEL UP plate reaches 11 pt into the tile.
        .padding(.top, 12).padding(.bottom, 10)
    }

    private func name(_ size: CGFloat) -> some View {
        Text(skill.id.displayName).font(IronroadStyle.gameFont(size: size)).lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(IronroadStyle.cream)
    }

    private func level(_ size: CGFloat) -> some View {
        Text(skill.level.map(String.init) ?? "–").font(IronroadStyle.gameFont(size: size))
            .foregroundStyle(IronroadStyle.figure)
            .contentTransition(.numericText(value: Double(skill.level ?? 0)))
            .animation(.easeOut(duration: 0.4), value: skill.level)
    }

    @ViewBuilder private func bar(_ height: CGFloat) -> some View {
        if let bar = skill.bar { PhoneLampRitualBarView(bar: bar, height: height) } else { Color.clear.frame(height: height) }
    }

    private func levelUp(_ regained: Int?) -> some View {
        Text(regained.map { LampRitualCopy.backTo($0).uppercased() } ?? LampRitualCopy.levelUpBadge).font(IronroadStyle.gameFont(size: PadPanes.Size.caption))
            .foregroundStyle(PhoneLampRitualPalette.levelUpText)
            .lineLimit(1).padding(.horizontal, 7).frame(height: 20)
            .background(RoundedRectangle(cornerRadius: 3).fill(PhoneLampRitualPalette.levelUpFill))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(PhoneLampRitualPalette.levelUpBorder, lineWidth: 1))
    }
}

// MARK: - How many

private struct PadLampChip: View {
    let title: String
    let isChosen: Bool
    var minWidth: CGFloat = 56
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            Text(title).font(IronroadStyle.gameFont(size: 21)).lineLimit(1).fixedSize().padding(.horizontal, minWidth < 56 ? 6 : 12)
                .frame(minWidth: minWidth, minHeight: LampRitualPadLayout.chipHeight)
                .foregroundStyle(isChosen ? PhoneLampRitualPalette.chipSelectedText : IronroadStyle.muted)
                .background(Capsule().fill(isChosen ? PhoneLampRitualPalette.chipSelectedFill : PhoneLampRitualPalette.chipFill))
                .overlay(Capsule().stroke(isChosen ? PhoneLampRitualPalette.chipSelectedBorder : PhoneLampRitualPalette.chipBorder))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .padHover(cornerRadius: LampRitualPadLayout.chipHeight / 2)
    }
}

/// From four lamps up: fewer, how many, more, in one gold pill beside the chips.
private struct PadLampCount: View {
    @Binding var quantity: Int
    let range: ClosedRange<Int>

    var body: some View {
        HStack(spacing: 0) {
            step(-1, "pad.lamp.quantity.fewer") { sign(isPlus: false) }
            Text("×\(quantity)").font(IronroadStyle.gameFont(size: 21)).monospacedDigit()
                .lineLimit(1).fixedSize().frame(minWidth: 34)
                .foregroundStyle(PhoneLampRitualPalette.chipSelectedText)
            step(1, "pad.lamp.quantity.more") { sign(isPlus: true) }
        }
        .frame(height: LampRitualPadLayout.chipHeight)
        .background(Capsule().fill(PhoneLampRitualPalette.chipSelectedFill))
        .overlay(Capsule().stroke(PhoneLampRitualPalette.chipSelectedBorder))
    }

    private func step(_ by: Int, _ identifier: String, @ViewBuilder label: () -> some View) -> some View {
        let isPossible = range.contains(quantity + by)
        return Button { if range.contains(quantity + by) { quantity += by } } label: {
            label().frame(width: 42, height: LampRitualPadLayout.chipHeight).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .padHover(cornerRadius: LampRitualPadLayout.chipHeight / 2)
        .disabled(!isPossible)
        .opacity(isPossible ? 1 : 0.4)
        .accessibilityIdentifier(identifier)
    }

    private func sign(isPlus: Bool) -> some View {
        ZStack {
            Rectangle().frame(width: 13, height: 3)
            if isPlus { Rectangle().frame(width: 3, height: 13) }
        }
        .foregroundStyle(PhoneLampRitualPalette.chipSelectedText)
    }
}

// MARK: - What the chosen lamps would do

/// The iPhone's drawer, standing on the foot of the plate. It has no handle:
/// every skill stays in view, so another is one tap away.
private struct PadLampPanel: View {
    let option: LampSpendPresentation.SkillOption
    let bar: LampRitualBar
    let grade: LampGrade
    let quantity: Int
    let isRoomy: Bool
    let onSubmit: () -> Void
    let onProgress: (Double) -> Void

    /// Without a gain the skill cannot take this many lamps, and its own line says why.
    private var promise: String {
        option.preview.map { PhoneLampRitualDrawer.gainLines($0, grade: grade, quantity: quantity) } ?? option.detail
    }

    var body: some View {
        let size = isRoomy ? PadPanes.Size.body : PadPanes.Size.small
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: isRoomy ? 18 : 12) {
                SkillIcon(skill: option.skill).frame(width: isRoomy ? 52 : 42, height: isRoomy ? 52 : 42)
                Text(option.skill.displayName).font(IronroadStyle.gameFont(size: isRoomy ? 28 : 25)).foregroundStyle(IronroadStyle.figure)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .accessibilityIdentifier("phone.lamp.ritual.drawer.skill")
            }
            IronroadStyle.numberText(promise, size: size).lineSpacing(isRoomy ? 6 : 4).foregroundStyle(IronroadStyle.cream)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, isRoomy ? 14 : 9)
            PhoneLampRitualBarView(bar: bar, height: 10).padding(.top, isRoomy ? 20 : 13)
            HStack(spacing: 0) {
                Text(LampRitualCopy.levelCaption(option.level ?? 0)).foregroundStyle(IronroadStyle.muted)
                Spacer()
                if let next = LampRitualCopy.nextLevelCaption(after: option.level ?? 0) {
                    Text(next).foregroundStyle(bar.crossesLevel ? IronroadStyle.figure : IronroadStyle.muted)
                }
                if bar.crossesLevel {
                    PhoneLampRitualStar().fill(IronroadStyle.figure).frame(width: 14, height: 14).padding(.leading, 4)
                }
            }
            .font(IronroadStyle.gameFont(size: size))
            .padding(.top, isRoomy ? 10 : 7)
            PhoneLampHoldButton(skillName: option.skill.displayName, quantity: quantity, onSubmit: onSubmit, onProgress: onProgress)
                .id("\(option.skill.rawValue)-\(quantity)")
                .padHover(cornerRadius: 26)
                .hoverEffectDisabled(!option.isAvailable)
                .opacity(option.isAvailable ? 1 : 0.45)
                .allowsHitTesting(option.isAvailable)
                .padding(.top, isRoomy ? 20 : 12)
        }
        .padding(.horizontal, isRoomy ? 21 : 15)
        .padding(.top, isRoomy ? 20 : 12)
        .padding(.bottom, isRoomy ? 20 : 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lampRitualPanel(cornerRadius: 19)
        .identifiedBackdrop("phone.lamp.ritual.drawer")
    }
}

// MARK: - What came of it

/// Everything the result says under the gain, and its two buttons.
struct PadLampResultWords: View {
    let layout: LampRitualPadLayout
    let outcome: LampRitualOutcome
    let celebrates: Bool
    let freshBar: LampRitualBar?
    /// Nil where another cannot be rubbed.
    let left: Int?
    let rubAnother: () -> Void
    let back: () -> Void

    var body: some View {
        let isRoomy = layout.isRoomy
        ZStack(alignment: .topLeading) {
            VStack(spacing: isRoomy ? 12 : 7) {
                Spacer(minLength: 0).frame(maxHeight: 8)
                if outcome.duplicate {
                    Text(LampRitualCopy.earlierRubConfirmed)
                        .font(IronroadStyle.gameFont(size: PadPanes.Size.small)).foregroundStyle(IronroadStyle.muted)
                }
                Text(LampRitualCopy.resultHeadline(skill: outcome.skill, levelBefore: outcome.levelBefore,
                                                   levelAfter: outcome.levelAfter, duplicate: outcome.duplicate, isRegained: outcome.isRegained))
                    .font(IronroadStyle.gameFont(size: isRoomy ? 34 : 27))
                    .foregroundStyle(celebrates ? IronroadStyle.figure : IronroadStyle.cream)
                    .lineLimit(1).minimumScaleFactor(0.6)
                if let freshBar { progress(freshBar, isRoomy: isRoomy) }
                if celebrates, !outcome.isRegained {
                    Text(PhoneLevelUpSequence.Gain(skill: outcome.skill, before: outcome.levelBefore,
                                                   after: outcome.levelAfter).congratulations)
                        .font(IronroadStyle.gameFont(size: PadPanes.Size.caption)).multilineTextAlignment(.center)
                        .foregroundStyle(IronroadStyle.muted)
                        .lineLimit(isRoomy ? 2 : 1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
            }
            .placed(layout.resultWords)
            buttons.placed(layout.buttons)
        }
    }

    private func progress(_ bar: LampRitualBar, isRoomy: Bool) -> some View {
        VStack(spacing: isRoomy ? 14 : 9) {
            PhoneLampRitualBarView(bar: bar, height: 10)
            HStack {
                Text(LampRitualCopy.levelCaption(outcome.levelAfter)).foregroundStyle(IronroadStyle.cream)
                Spacer()
                if let next = LampRitualCopy.nextLevelCaption(after: outcome.levelAfter) {
                    Text(next).foregroundStyle(IronroadStyle.muted)
                }
            }
            .font(IronroadStyle.gameFont(size: isRoomy ? 19 : 17))
        }
        .padding(.horizontal, isRoomy ? 19 : 15)
        .padding(.top, isRoomy ? 22 : 15).padding(.bottom, isRoomy ? 16 : 11)
        .lampRitualPanel()
    }

    private var buttons: some View {
        let row = layout.buttonsShareARow ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 9))
        return row {
            if let left {
                Button(action: rubAnother) { label(LampRitualCopy.rubAnother(left: left)) }
                    .buttonStyle(PhoneLampRitualPrimaryButtonStyle())
                    .padHover(cornerRadius: 26)
                    .accessibilityIdentifier("phone.lamp.ritual.rub-another")
            }
            Button(action: back) { label(LampRitualCopy.backToInventory) }
                .buttonStyle(PhoneLampRitualSecondaryButtonStyle())
                .padHover(cornerRadius: 26)
                .accessibilityIdentifier("phone.lamp.ritual.back")
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
    }

    private func label(_ words: String) -> some View {
        Text(words).lineLimit(1).minimumScaleFactor(0.75).padding(.horizontal, 14)
    }
}

/// Why nothing can be rubbed yet, over the one thing to do about it.
private struct PadLampFailure: View {
    let failure: LampRitualFailure
    let isWorking: Bool
    let checkResult: () -> Void
    let reloadRecovery: () -> Void
    let tryAgain: () -> Void

    var body: some View {
        VStack(spacing: 22) {
            VStack(alignment: .leading, spacing: 14) {
                Text(failure.message).lineSpacing(5).fixedSize(horizontal: false, vertical: true)
                if isWorking {
                    ProgressView(LampRitualCopy.pending).tint(IronroadStyle.figure).foregroundStyle(IronroadStyle.muted)
                }
            }
            .font(IronroadStyle.gameFont(size: PadPanes.Size.body)).foregroundStyle(IronroadStyle.cream)
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(PhoneLampRitualPalette.messageFill))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(PhoneLampRitualPalette.secondaryBorder, lineWidth: 1))
            PhoneLampRitualFailureAction(failure: failure, isWorking: isWorking, checkResult: checkResult,
                                         reloadRecovery: reloadRecovery, tryAgain: tryAgain)
                .padHover(cornerRadius: 26)
        }
        .identifiedBackdrop("phone.lamp.ritual.failure")
    }
}

// MARK: - Its place on the kit page

/// The ritual over the whole kit page. It is part of the page rather than a
/// cover, so the player's four figures stay in view; the rail rests while the
/// light plays (`KitPlace.isRubbing`).
struct PadLampRitual: View {
    let bag: InventoryBag

    var body: some View {
        if let selection = bag.place.rubbingLamp, let grade = LampGrade(itemID: selection.stack.itemID) {
            PhoneLampRitualScreen(grade: grade,
                                  held: bag.bagItems.first { $0.itemID == grade.itemID }?.quantity ?? 0,
                                  skills: bag.skills, settings: bag.settings, book: bag.lampSpends,
                                  bagReadStartedAt: bag.bagReadStartedAt, onSpent: bag.onBagChanged,
                                  session: bag.place.ritual, close: { bag.place.rubbingLamp = nil })
        }
    }
}

#if DEBUG
/// Takes the ritual to a state worth a picture, from the words after the lamp
/// in `--ironroad-open=kit/lamp/<lamp>`: `chosen/<skill>/<n>`, `light/<skill>/<n>`
/// which goes on burning, `rub/<skill>/<n>`, `earlier/<skill>/<n>` which checks
/// a rub whose answer was lost, `loading` and `unknown`.
@MainActor
enum PadLampReview {
    enum Levels { case loading, unknown }

    static func act(on screen: PhoneLampRitualScreen) async {
        let session = screen.session, words = session.reviewWords
        guard let first = words.first else { return }
        // The screen looks for an unanswered rub first, and starts over from there.
        while !session.hasBegun, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) }
        switch first {
        case "loading": session.reviewLevels = .loading
        case "unknown": session.reviewLevels = .unknown
        default: break
        }
        guard screen.levelsAreLive, words.count > 1, let skill = Skill(rawValue: words[1]) else { return }
        session.reviewWords = []
        if words.count > 2, let count = Int(words[2]) {
            session.quantity = count
            session.showsMore = count > 3
        }
        session.phase = LampRitualFlow.reduce(session.phase, .select(skill))
        guard first != "chosen", let option = screen.options.first(where: { $0.skill == skill }) else { return }
        session.reviewHoldsLight = first == "light"
        screen.submit(option)
        guard first == "earlier" else { return }
        while !session.phase.hasFailed, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
        screen.checkResult()
    }
}
#endif
