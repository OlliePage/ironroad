import IronroadCore
import SwiftUI

/// Rubbing lamps (`it-lamps`): choose how many of the stack, choose a skill
/// from the fixed grid order with what the lamps would pay it, confirm once.
/// The lamps are rubbed one at a time on the server, so the preview and the
/// payout both come from `LampSpend`; the result shows what was actually paid.
struct PhoneLampSpendSheet: View {
    let grade: LampGrade
    @ObservedObject var skills: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    let onSpent: @MainActor () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var held: Int
    @State private var quantity = 1
    @State private var confirming: LampSpendPresentation.SkillOption?
    @State private var draft: LampSpendDraft?
    @State private var isSpending = false
    @State private var result: String?
    @State private var errorMessage: String?

    init(grade: LampGrade, held: Int, skills: SkillGridViewModel, settings: ConnectionSettings,
         onSpent: @escaping @MainActor () async -> Void) {
        self.grade = grade
        self.skills = skills
        self.settings = settings
        self.onSpent = onSpent
        _held = State(initialValue: held)
    }

    private var name: String { LampSpendPresentation.lampName(grade) }
    private var range: ClosedRange<Int>? { LampSpendPresentation.quantityRange(held: held) }
    /// Empty until the skill model holds real levels: before its first read it
    /// shows a level-1 seed, which would preview the wrong payout.
    private var options: [LampSpendPresentation.SkillOption] {
        guard skills.hasLoadedOnce else { return [] }
        let totals = Dictionary(uniqueKeysWithValues: skills.snapshots.map { ($0.skill, $0.totalXP) })
        return LampSpendPresentation.options(grade: grade, quantity: quantity, totalXPBySkill: totals)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 16) {
                        PhoneBagItemArt(stack: ItemStack(itemID: grade.itemID, quantity: held)).frame(width: 56, height: 56)
                        Text("\(held.formatted()) in the bag").font(.headline)
                    }
                    if let range {
                        Stepper(value: $quantity, in: range) {
                            Text("\(LampSpendPresentation.lampsLabel): \(quantity)").monospacedDigit()
                        }
                        .disabled(isSpending)
                        .accessibilityIdentifier("phone.lamp.quantity")
                    }
                }
                if let result {
                    Section { Text(result).font(.headline).accessibilityIdentifier("phone.lamp.result") }
                }
                if let errorMessage {
                    Section { Text(errorMessage).accessibilityIdentifier("phone.lamp.error") }
                }
                if range != nil, !skills.hasLoadedOnce {
                    Section { Text(LampSpendPresentation.levelsLoading).accessibilityIdentifier("phone.lamp.loading") }
                }
                if range != nil, skills.hasLoadedOnce {
                    Section(LampSpendPresentation.pickSkill) {
                        ForEach(options) { option in
                            Button { confirming = option } label: { row(option) }
                                .disabled(!option.isAvailable || isSpending)
                                .accessibilityIdentifier("phone.lamp.skill.\(option.skill.rawValue)")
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
                if isSpending {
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
        guard !isSpending else { return }
        guard let read = settings.configuration, let write = settings.writeConfiguration, write.url == read.url else {
            errorMessage = LampSpendPresentation.failureWriteKey
            return
        }
        // Kept after a failure: retrying the same choice resends the same id,
        // and the server replays a spend that did land instead of repeating it.
        let draft = LampSpendDraft.make(grade: grade, skill: skill, quantity: quantity, previous: draft)
        self.draft = draft
        isSpending = true
        defer { isSpending = false }
        do {
            let response = try await SkillsAPIClient(baseURL: read.url, readKey: read.key, appWriteKey: write.key)
                .spendLamps(draft.request)
            self.draft = nil
            result = LampSpendPresentation.resultMessage(response)
            errorMessage = nil
            held = response.bag.stacks.first { $0.itemID == grade.itemID }?.quantity ?? 0
            await onSpent()
        } catch SkillsAPIError.transport {
            errorMessage = LampSpendPresentation.failureUnreachable
        } catch SkillsAPIError.conflict {
            errorMessage = LampSpendPresentation.failureNotApplied
            await onSpent()
        } catch SkillsAPIError.writeNotConfigured, SkillsAPIError.unauthorised {
            errorMessage = LampSpendPresentation.failureWriteKey
        } catch {
            errorMessage = LampSpendPresentation.failureOther
            await onSpent()
        }
    }
}
