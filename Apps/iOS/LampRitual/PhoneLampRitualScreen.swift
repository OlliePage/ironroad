import IronroadCore
import SwiftUI

struct PhoneLampRitualScreen: View {
    let grade: LampGrade
    let held: Int
    @ObservedObject var skills: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var book: PhoneLampSpendBook
    let bagReadStartedAt: Date?
    let onSpent: @MainActor () async -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: LampRitualPhase = .choosing
    @State private var quantity = 1
    @State private var showsMore = false
    @State private var levelsNeededSince = Date()
    @State private var spendSettledAt = Date()
    @State private var holdProgress = 0.0

    private var totals: [Skill: Double] {
        Dictionary(uniqueKeysWithValues: skills.snapshots.map { ($0.skill, $0.totalXP) })
    }
    private var levelsAreLive: Bool {
        LampSpendPresentation.levelsAreLive(lastReadStartedAt: skills.lastSuccessfulReadStartedAt, neededSince: levelsNeededSince)
    }
    private var stockFresh: Bool { (bagReadStartedAt ?? .distantPast) >= spendSettledAt }
    private var options: [LampSpendPresentation.SkillOption] {
        guard levelsAreLive else { return [] }
        return LampSpendPresentation.options(grade: grade, quantity: quantity, totalXPBySkill: totals)
    }
    private func bar(_ option: LampSpendPresentation.SkillOption) -> LampRitualBar {
        LampRitualBar.preview(totalXP: totals[option.skill] ?? 0, outcome: option.preview)
    }
    private var selectedSkill: Skill? {
        if case .selected(let skill) = phase { return skill }
        return nil
    }

    var body: some View {
        ZStack {
            IronroadStyle.background.ignoresSafeArea()
            content
        }
        .overlay(alignment: .topTrailing) {
            if !phase.isRevealing { Button("Done") { dismiss() }
                .font(.headline).padding(.horizontal, 14).frame(minWidth: 44, minHeight: 44)
                .background(Capsule().fill(Color(white: 0.17)))
                .padding(.trailing, 16).padding(.top, 8)
                .accessibilityIdentifier("phone.lamp.ritual.done") }
        }
        .foregroundStyle(IronroadStyle.cream)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.lamp.ritual")
        .onChange(of: held) { _, value in
            quantity = min(quantity, max(1, value))
            if value <= 3 { showsMore = false }
        }
        .onChange(of: phase) { _, _ in holdProgress = 0 }
        .onChange(of: quantity) { _, _ in holdProgress = 0 }
        .task {
            book.reload()
            phase = LampRitualFlow.initialPhase(hasPendingRequest: book.pendingRequest != nil,
                                                isStorageBlocked: book.isStorageBlocked)
            levelsNeededSince = Date()
            await skills.refresh()
        }
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .choosing, .selected, .submitting:
            chooser
        case .revealing(let outcome):
            PhoneLampRitualReveal(outcome: outcome, grade: grade) {
                phase = LampRitualFlow.reduce(phase, .revealFinished)
            }
        case .result(let outcome):
            PhoneLampRitualResult(
                outcome: outcome,
                freshBar: levelsAreLive ? totals[outcome.skill].map { LampRitualBar.preview(totalXP: $0, outcome: nil) } : nil,
                left: held > 0 ? held : nil,
                offersRubAnother: LampRitualFlow.offersRubAnother(left: held, stockFresh: stockFresh, levelsLive: levelsAreLive),
                rubAnother: {
                    quantity = 1
                    showsMore = false
                    phase = LampRitualFlow.reduce(phase, .rubAnother)
                    if options.first(where: { $0.skill == outcome.skill })?.isAvailable == true {
                        phase = LampRitualFlow.reduce(phase, .select(outcome.skill))
                    }
                },
                back: { dismiss() })
        case .failed(let failure):
            PhoneLampRitualFailureView(
                failure: failure, isWorking: book.isSpending,
                checkResult: {
                    Task {
                        guard await book.retry() else {
                            phase = LampRitualFlow.initialPhase(hasPendingRequest: book.pendingRequest != nil,
                                                                isStorageBlocked: book.isStorageBlocked)
                            return
                        }
                        if let outcome = book.lastOutcome {
                            phase = LampRitualFlow.reduce(phase, .confirmed(outcome))
                        } else if let next = book.lastFailure {
                            phase = LampRitualFlow.reduce(phase, .failed(next))
                        }
                        await markSettledAndRefresh()
                    }
                },
                reloadRecovery: {
                    book.reload()
                    phase = LampRitualFlow.initialPhase(hasPendingRequest: book.pendingRequest != nil,
                                                        isStorageBlocked: book.isStorageBlocked)
                },
                tryAgain: { phase = LampRitualFlow.reduce(phase, .dismissFailure) })
        }
    }

    private var chooser: some View {
        ScrollView {
            VStack(spacing: 14) {
                Text(LampSpendPresentation.lampName(grade)).font(IronroadStyle.gameFont(size: 20))
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12)
                ZStack {
                    Circle().fill(RadialGradient(colors: [Color(red: 1, green: 0.91, blue: 0.63).opacity(0.3 + 0.5 * holdProgress), .clear],
                                                 center: .center, startRadius: 0, endRadius: 150))
                        .frame(width: 300, height: 300)
                    ItemArtwork(itemID: grade.itemID, fit: .slot)
                        .frame(width: 260, height: 260)
                        .brightness(0.15 * holdProgress)
                        .shadow(color: IronroadStyle.figure.opacity(0.6 * holdProgress), radius: 18)
                        .rotationEffect(.degrees(reduceMotion ? 0 : -6 * holdProgress))
                }
                .frame(height: 260)
                quantityChips
                Text(LampRitualCopy.prompt).font(IronroadStyle.gameFont(size: 22))
                Text(LampRitualCopy.promptDetail(quantity: quantity)).font(.footnote).foregroundStyle(IronroadStyle.muted)
                grid
            }
            .padding(.horizontal, 16)
            .padding(.bottom, selectedSkill == nil ? 24 : 300)
        }
        .overlay(alignment: .bottom) {
            if let skill = selectedSkill, let option = options.first(where: { $0.skill == skill }) {
                PhoneLampRitualDrawer(option: option, bar: bar(option), grade: grade, quantity: quantity, onSubmit: {
                    submit(skill)
                }, onProgress: { holdProgress = $0 })
                .padding(12)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom))
            }
        }
        .overlay {
            if phase.isSubmitting {
                ZStack {
                    Color.black.opacity(0.35).ignoresSafeArea()
                    ProgressView(LampRitualCopy.pending).tint(IronroadStyle.figure)
                        .padding(20)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.08).opacity(0.96)))
                }
                .accessibilityIdentifier("phone.lamp.ritual.pending")
            }
        }
    }

    private var quantityChips: some View {
        HStack(spacing: 8) {
            ForEach(LampRitualQuantity.chips(held: held), id: \.self) { count in
                chip("×\(count)", selected: quantity == count && !showsMore) { quantity = count; showsMore = false }
                    .accessibilityIdentifier("phone.lamp.ritual.quantity.\(count)")
            }
            if LampRitualQuantity.offersMore(held: held), let range = LampSpendPresentation.quantityRange(held: held) {
                if showsMore {
                    Stepper(value: $quantity, in: 4...range.upperBound) { Text("×\(quantity)").monospacedDigit() }
                        .frame(maxWidth: 170)
                } else {
                    chip(LampRitualCopy.more, selected: false) { quantity = 4; showsMore = true }
                        .accessibilityIdentifier("phone.lamp.ritual.quantity.more")
                }
            }
        }
        .disabled(phase.isSubmitting)
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(IronroadStyle.gameFont(size: 17)).padding(.horizontal, 14).frame(minHeight: 44)
                .background(Capsule().fill(selected ? IronroadStyle.figure : Color(white: 0.1)))
                .foregroundStyle(selected ? IronroadStyle.background : IronroadStyle.muted)
                .overlay(Capsule().stroke(IronroadStyle.phoneBronze))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var grid: some View {
        if levelsAreLive {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(options) { option in
                    PhoneLampRitualTile(option: option, bar: bar(option), isSelected: selectedSkill == option.skill,
                                        isDimmed: selectedSkill != nil && selectedSkill != option.skill) {
                        phase = LampRitualFlow.reduce(phase, .select(option.skill))
                    }
                }
            }
        } else if skills.isLoading || skills.errorMessage == nil {
            ProgressView(LampSpendPresentation.levelsLoading).accessibilityIdentifier("phone.lamp.loading")
        } else {
            VStack {
                Text(LampSpendPresentation.levelsUnavailable)
                Button(LampSpendPresentation.retryLevels) { Task { await skills.refresh() } }.frame(minHeight: 44)
            }
        }
    }

    private func submit(_ skill: Skill) {
        let next = LampRitualFlow.reduce(phase, .holdCompleted)
        guard next != phase else { return }
        phase = next
        Task {
            guard await book.spend(grade: grade, skill: skill, quantity: quantity) else {
                phase = LampRitualFlow.initialPhase(hasPendingRequest: book.pendingRequest != nil,
                                                    isStorageBlocked: book.isStorageBlocked)
                return
            }
            if let outcome = book.lastOutcome {
                phase = LampRitualFlow.reduce(phase, .confirmed(outcome))
            } else {
                phase = LampRitualFlow.reduce(phase, .failed(book.lastFailure ?? .unconfirmed))
            }
            await markSettledAndRefresh()
        }
    }

    // Both stamps move together with the phase change so "Rub another" is never offered on stock read before the spend.
    private func markSettledAndRefresh() async {
        let now = Date()
        levelsNeededSince = now
        spendSettledAt = now
        await onSpent()
    }
}

private extension LampRitualPhase {
    var isRevealing: Bool { if case .revealing = self { return true }; return false }
    var isSubmitting: Bool { if case .submitting = self { return true }; return false }
}
