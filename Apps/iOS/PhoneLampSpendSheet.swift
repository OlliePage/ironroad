import IronroadCore
import SwiftUI

/// Lamp spends whose answer never arrived, kept for the life of the app
/// rather than the sheet, so closing and reopening the sheet and retrying
/// resends the same request id instead of rubbing more lamps.
@MainActor
final class PhoneLampSpendBook: ObservableObject {
    @Published var pending = LampSpendPendingRequests()
}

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
    @State private var isSpending = false
    @State private var result: String?
    @State private var errorMessage: String?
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
                if range != nil {
                    if levelsAreLive {
                        Section(LampSpendPresentation.pickSkill) {
                            ForEach(options) { option in
                                Button { confirming = option } label: { row(option) }
                                    .disabled(!option.isAvailable || isSpending)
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
            .task {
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
        guard !isSpending else { return }
        guard let read = settings.configuration, let write = settings.writeConfiguration, write.url == read.url else {
            errorMessage = LampSpendPresentation.failureWriteKey
            return
        }
        let request = book.pending.request(grade: grade, skill: skill, quantity: quantity)
        isSpending = true
        defer { isSpending = false }
        do {
            let response = try await SkillsAPIClient(baseURL: read.url, readKey: read.key, appWriteKey: write.key)
                .spendLamps(request)
            book.pending.settle(request)
            result = LampSpendPresentation.resultMessage(response)
            errorMessage = nil
        } catch SkillsAPIError.conflict, SkillsAPIError.invalidRequest {
            book.pending.settle(request)
            errorMessage = LampSpendPresentation.failureNotApplied
        } catch SkillsAPIError.writeNotConfigured, SkillsAPIError.unauthorised {
            book.pending.settle(request)
            errorMessage = LampSpendPresentation.failureWriteKey
        } catch SkillsAPIError.transport {
            // No answer: the spend may have landed. The request stays pending
            // so a retry replays it rather than rubbing again.
            errorMessage = LampSpendPresentation.failureUnreachable
        } catch {
            errorMessage = LampSpendPresentation.failureOther
        }
        // Whatever happened, show the bag and levels as the server now has
        // them, and wait for that read before previewing again.
        levelsNeededSince = Date()
        await onSpent()
    }
}
