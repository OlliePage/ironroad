import IronroadCore
import SwiftUI

/// Rubbing lamps (`it-lamps`): choose how many of the stack, choose a skill
/// from the fixed grid order with what the lamps would pay it, confirm once.
/// The lamps are rubbed one at a time on the server, so the preview and the
/// payout both come from `LampSpend`; the result shows what was actually paid.
struct PhoneLampSpendSheet: View {
    let grade: LampGrade
    /// The stack as the bag last read it, so a refresh after a spend (or a
    /// lost answer) shows what is really left.
    let held: Int
    @ObservedObject var skills: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var book: PhoneLampSpendBook
    let onSpent: @MainActor () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var quantity = 1
    @State private var confirming: LampSpendPresentation.SkillOption?
    /// Previews wait for a skills read started after this: the sheet opening,
    /// then each spend.
    @State private var levelsNeededSince = Date()

    private var name: String { LampSpendPresentation.lampName(grade) }
    private var range: ClosedRange<Int>? { LampSpendPresentation.quantityRange(held: held) }
    private var levelsAreLive: Bool {
        LampSpendPresentation.levelsAreLive(lastReadStartedAt: skills.lastSuccessfulReadStartedAt,
                                            neededSince: levelsNeededSince)
    }
    private var options: [LampSpendPresentation.SkillOption] {
        guard levelsAreLive else { return [] }
        let totals = Dictionary(uniqueKeysWithValues: skills.snapshots.map { ($0.skill, $0.totalXP) })
        return LampSpendPresentation.options(grade: grade, quantity: quantity, totalXPBySkill: totals)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 16) {
                        PhoneBagItemArt(stack: ItemStack(itemID: grade.itemID, quantity: held)).frame(width: 56, height: 56)
                        Text("\(held.formatted()) in your inventory").font(.headline)
                    }
                    if let range {
                        Stepper(value: $quantity, in: range) {
                            Text("\(LampSpendPresentation.lampsLabel): \(quantity)").monospacedDigit()
                        }
                        .disabled(book.isSpending || book.needsRecovery)
                        .accessibilityIdentifier("phone.lamp.quantity")
                    }
                }
                Section { PhoneLampRecoveryPanel(book: book, onRecovered: refreshAfterSpend) }
                if range != nil && book.canStartNewSpend {
                    if levelsAreLive {
                        Section(LampSpendPresentation.pickSkill) {
                            ForEach(options) { option in
                                Button { confirming = option } label: { row(option) }
                                    .disabled(!option.isAvailable || book.isSpending)
                                    .accessibilityIdentifier("phone.lamp.skill.\(option.skill.rawValue)")
                            }
                        }
                    } else if skills.isLoading || skills.errorMessage == nil {
                        Section {
                            ProgressView(LampSpendPresentation.levelsLoading).accessibilityIdentifier("phone.lamp.loading")
                        }
                    } else {
                        Section {
                            Text(LampSpendPresentation.levelsUnavailable)
                            Button(LampSpendPresentation.retryLevels) { Task { await skills.refresh() } }
                                .frame(minHeight: 44)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(IronroadStyle.background)
            .foregroundStyle(IronroadStyle.cream)
            .navigationTitle(name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.frame(minWidth: 44, minHeight: 44)
                }
                if book.isSpending {
                    ToolbarItem(placement: .principal) { ProgressView(LampSpendPresentation.working) }
                }
            }
            .confirmationDialog(
                confirming.map { LampSpendPresentation.confirmationTitle(grade: grade, quantity: quantity, skill: $0.skill) } ?? "",
                isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
                titleVisibility: .visible,
                presenting: confirming
            ) { option in
                Button(LampSpendPresentation.menuVerb) { Task { await spend(on: option.skill) } }
                Button("Cancel", role: .cancel) {}
            } message: { option in
                if let preview = option.preview {
                    Text(LampSpendPresentation.confirmationMessage(skill: option.skill, outcome: preview))
                }
            }
            .onChange(of: held) { _, value in
                if let range = LampSpendPresentation.quantityRange(held: value) { quantity = min(quantity, range.upperBound) }
            }
            .task {
                book.reload()
                levelsNeededSince = Date()
                await skills.refresh()
            }
        }
        .accessibilityIdentifier("phone.lamp.sheet")
    }

    private func row(_ option: LampSpendPresentation.SkillOption) -> some View {
        HStack(spacing: 12) {
            SkillIcon(skill: option.skill).frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(option.skill.displayName).font(.body.weight(.semibold))
                Text(option.detail).font(.subheadline).monospacedDigit()
                    .foregroundStyle(option.isAvailable ? IronroadStyle.figure : IronroadStyle.muted)
            }
        }
        .frame(minHeight: 44)
        .opacity(option.isAvailable ? 1 : 0.6)
        .accessibilityElement(children: .combine)
    }

    private func spend(on skill: Skill) async {
        await book.spend(grade: grade, skill: skill, quantity: quantity)
        await refreshAfterSpend()
    }

    private func refreshAfterSpend() async {
        levelsNeededSince = Date()
        await onSpent()
    }
}

/// Shared by the normal lamp sheet and Inventory's stock-independent recovery
/// sheet. Checking a saved result never creates or edits its request.
struct PhoneLampRecoveryPanel: View {
    @ObservedObject var book: PhoneLampSpendBook
    let onRecovered: @MainActor () async -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let request = book.pendingRequest, let grade = LampGrade(itemID: ItemID(rawValue: request.itemID)) {
                Text("Unfinished lamp spend").font(.headline)
                Text("\(request.quantity) × \(LampSpendPresentation.lampName(grade)) · \(request.skill.displayName)")
                    .fixedSize(horizontal: false, vertical: true)
                Text("Check the earlier result, even if no lamps remain in your inventory.")
                    .font(.subheadline).fixedSize(horizontal: false, vertical: true)
                Button("Check result") {
                    Task { await book.retry(); await onRecovered() }
                }.frame(minHeight: 44).disabled(book.isSpending || book.isStorageBlocked)
                    .accessibilityIdentifier("phone.lamp.recovery.retry")
            }
            if let message = book.resultMessage {
                Text(message).font(.headline).accessibilityIdentifier("phone.lamp.result")
            }
            if let message = book.errorMessage {
                Text(message).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("phone.lamp.error")
            }
            if book.isStorageBlocked {
                Button("Try loading recovery") { book.reload() }
                    .frame(minHeight: 44).accessibilityIdentifier("phone.lamp.recovery.reload")
            }
            if book.isSpending { ProgressView("Checking lamp result…") }
        }
        .foregroundStyle(IronroadStyle.cream)
        .accessibilityIdentifier("phone.lamp.recovery")
    }
}
