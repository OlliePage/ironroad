import IronroadCore
import SwiftUI

/// Which skill a Whetstone from the bag is used on. It takes the place of the
/// bag inside the panel, on the iPhone and on the iPad's kit page, as the stall does.
struct PhoneWhetstoneSheet: View {
    let book: WhetstoneBook
    @ObservedObject var skills: SkillGridViewModel
    /// The stone is at work: the sentence for the strip under the bag.
    let onUsed: @MainActor (String) async -> Void
    let close: () -> Void
    @State private var chosen: Skill?
    @State private var refusal: String?

    private var options: [WhetstonePresentation.SkillOption] {
        WhetstonePresentation.options(
            totalXPBySkill: Dictionary(uniqueKeysWithValues: skills.snapshots.map { ($0.skill, $0.totalXP) }), atWork: book.atWork)
    }

    var body: some View {
        VStack(spacing: 14) {
            heading
            ScrollView {
                VStack(spacing: 6) { ForEach(options) { row($0) } }
            }
            .scrollIndicators(.hidden)
            if let refusal {
                IronroadStyle.wordsText(refusal, size: 16).foregroundStyle(IronroadStyle.lagging)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("phone.whetstone.refusal")
            }
            Button { use() } label: {
                Text(book.isSending ? WhetstonePresentation.working : WhetstonePresentation.button(for: chosen)).lineLimit(1)
            }
            .buttonStyle(CelebrationButtonStyle(kind: .primary))
            .disabled(chosen == nil || book.isSending)
            .opacity(chosen == nil || book.isSending ? 0.45 : 1)
            .accessibilityIdentifier("phone.whetstone.use")
        }
        .frame(maxWidth: PadPanes.readingWidth)
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background { PhoneDestinationBackground() }
        .task { await skills.refresh() }
        .containerIdentifier("phone.whetstone")
    }

    private var heading: some View {
        HStack(spacing: 12) {
            ItemArtwork(itemID: Whetstone.itemID, fit: .slot).frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 4) {
                Text(ItemCatalog.name(of: Whetstone.itemID)).font(IronroadStyle.gameFont(size: 24)).lineLimit(1)
                    .foregroundStyle(IronroadStyle.figure)
                IronroadStyle.wordsText(ItemExamine.text(for: Whetstone.itemID), size: 16).foregroundStyle(IronroadStyle.cream)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button(action: close) {
                Text("Cancel").font(IronroadStyle.gameFont(size: 17)).lineLimit(1)
                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(IronroadStyle.figure)
            .disabled(book.isSending)
            .accessibilityIdentifier("phone.whetstone.cancel")
        }
    }

    private func row(_ option: WhetstonePresentation.SkillOption) -> some View {
        let isChosen = option.skill == chosen
        return Button { chosen = option.skill; refusal = nil } label: {
            HStack(spacing: 12) {
                SkillIcon(skill: option.skill).frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.skill.displayName).font(IronroadStyle.gameFont(size: 19)).foregroundStyle(IronroadStyle.cream).lineLimit(1)
                    Text(option.level.map { "Level \($0)" } ?? "–").font(IronroadStyle.gameFont(size: 15))
                        .foregroundStyle(IronroadStyle.muted).lineLimit(1)
                }
                Spacer(minLength: 8)
                IronroadStyle.numberText(option.detail, size: 17).lineLimit(1)
                    .foregroundStyle(option.isAvailable ? IronroadStyle.figure : IronroadStyle.muted)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 56)
            .stoneSurface(IronroadStyle.well, border: isChosen ? IronroadStyle.figure : IronroadStyle.phoneBronze, cornerRadius: 5,
                          seed: option.skill.designSeed &+ 5_700)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!option.isAvailable || book.isSending)
        .opacity(option.isAvailable ? 1 : 0.55)
        .accessibilityIdentifier("phone.whetstone.skill.\(option.skill.rawValue)")
    }

    private func use() {
        guard let chosen else { return }
        refusal = nil
        Task {
            switch await book.use(on: chosen) {
            case .used(let words)?:
                await onUsed(words)
                close()
            case .refused(let words)?: refusal = words
            case nil: break
            }
        }
    }
}

/// On a skill's page: the stone at work on it, and how much it has still to add.
struct PhoneWhetstoneAtWork: View {
    let skill: Skill
    @Environment(WhetstoneBook.self) private var book: WhetstoneBook?

    var body: some View {
        if let stone = book?.stone(on: skill) {
            PhoneWhetstoneLine(stoneFigure: Whetstone.leftMessage(stone.left), nameSize: 15)
                .accessibilityIdentifier("phone.skill.\(skill.rawValue).whetstone")
        }
    }
}

/// With a workout's other extras: what Whetstones paid for it, a line for each skill.
struct PhoneWhetstonePayments: View {
    let workoutID: String
    var nameSize: CGFloat?
    @Environment(WhetstoneBook.self) private var book: WhetstoneBook?
    @Environment(\.logLook) private var look

    var body: some View {
        ForEach(WhetstonePresentation.paid(for: workoutID, in: book?.payments ?? [])) { line in
            PhoneWhetstoneLine(skill: line.skill, stoneFigure: line.paidXP, nameSize: nameSize ?? look.size(11, 15))
                .accessibilityIdentifier("phone.workout.whetstone.\(line.skill.rawValue)")
        }
    }
}

/// Drawn as the bonus weekend's and a drink's lines are.
private struct PhoneWhetstoneLine: View {
    var skill: Skill?
    /// Named apart from every other `figure`, which has no comma to draw.
    let stoneFigure: String
    let nameSize: CGFloat

    var body: some View {
        HStack(spacing: 8) {
            Text(ItemCatalog.name(of: Whetstone.itemID).uppercased()).font(IronroadStyle.font(.label, size: nameSize)).lineLimit(1)
            if let skill { SkillIcon(skill: skill).frame(width: 18, height: 18) }
            Spacer(minLength: 8)
            IronroadStyle.numberText(stoneFigure, size: 17).lineLimit(1)
        }
        .foregroundStyle(IronroadStyle.header)
        .padding(10)
        .stoneSurface(IronroadStyle.well, border: IronroadStyle.phoneBronze, cornerRadius: 4, seed: 3_397)
    }
}
