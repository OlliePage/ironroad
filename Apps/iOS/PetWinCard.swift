import IronroadCore
import SwiftUI

/// The pets a workout won, in one card: on its result, on its finish and at the
/// end of a run. Its ground is that of the cards it stands among, so whoever
/// places it gives it one.
struct PetWinCard: View {
    struct Look {
        let icon: CGFloat, mark: CGFloat, title: CGFloat, note: CGFloat
        let gap: CGFloat, side: CGFloat, top: CGFloat
        var least: CGFloat = 0

        /// The boards `PetDone`, `PadPetDone` and `PetResult`.
        static let finish = Look(icon: 56, mark: 24, title: 20, note: 17, gap: 10, side: 10, top: 10, least: 100)
        static let padFinish = Look(icon: 66, mark: 36, title: 23, note: 18, gap: 14, side: 14, top: 12)
        static let result = Look(icon: 64, mark: 36, title: 23, note: 18, gap: 14, side: 12, top: 12)
        /// Lower, because a run's page is full.
        static let run = Look(icon: 44, mark: 24, title: 20, note: 17, gap: 10, side: 10, top: 9)
    }

    /// In the order of the Stats page.
    let pets: [Skill]
    let look: Look

    var body: some View {
        HStack(spacing: look.gap) {
            VStack(spacing: 4) {
                ForEach(pets, id: \.self) { pet in
                    // Several stand one over another, each smaller, so that the card grows little.
                    PhonePetArt(skill: pet, owned: true, mark: pets.count > 1 ? 12 : look.mark)
                        .frame(width: icon, height: icon)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(pets, id: \.self) { pet in
                    IronroadStyle.wordsText(PetWinPresentation.title(pet), size: look.title)
                        .font(IronroadStyle.gameFont(size: look.title))
                        .foregroundStyle(IronroadStyle.figure)
                }
                IronroadStyle.wordsText(PetWinPresentation.note(pets: pets.count), size: look.note)
                    .font(IronroadStyle.gameFont(size: look.note))
                    .foregroundStyle(IronroadStyle.cream)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, look.side)
        .padding(.vertical, look.top)
        .frame(maxWidth: .infinity, minHeight: look.least)
        .containerIdentifier("phone.outcome.pet")
    }

    private var icon: CGFloat { pets.count > 1 ? 40 : look.icon }
}

/// The large feel of a won pet, as soon as the player can see it. Asked again
/// when the app comes to the front, because a page can be made behind it.
struct FeelsPetWin: ViewModifier {
    let isShown: Bool
    /// True once for a result, whichever screen asks first.
    let celebrates: () -> Bool
    @Environment(\.celebrationFeedback) private var feedback
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content.onChange(of: isShown && scenePhase != .background, initial: true) { _, isSeen in
            if isSeen, celebrates() { feedback.celebrate(.large) }
        }
    }
}
