import IronroadCore
import SwiftUI

/// A medal beside the workout that holds it, on whole pixels of the screen.
struct MedalMark: View {
    let medal: Medal
    /// The coin alone, for a line of words. On its ribbon it stands beside a big figure.
    var isCoin = false
    /// Its width.
    let size: CGFloat
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let art = isCoin ? CGSize(width: 17, height: 17) : CGSize(width: 23, height: 29)
        let width = WholePixelImage.side(within: size, grid: art.width, displayScale: displayScale)
        Image(isCoin ? medal.coin : medal.picture).resizable().interpolation(.none)
            .frame(width: width, height: width * art.height / art.width)
            .accessibilityIdentifier("medal.\(medal.rawValue)")
    }
}

/// What a workout holds, near the top of its page: "Silver, 6 km", and the pace that won it.
struct PhoneWorkoutMedals: View {
    let medals: [MedalHolder]

    var body: some View {
        ForEach(medals, id: \.distance) { holder in
            HStack(spacing: 11) {
                MedalMark(medal: holder.medal, size: 92.0 / 3)
                IronroadStyle.wordsText(MedalWords.title(holder), size: 22)
                    .font(IronroadStyle.gameFont(size: 22))
                    .foregroundStyle(IronroadStyle.figure)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("phone.workout.medal")
                Spacer(minLength: 6)
                IronroadStyle.numberText(MedalWords.paceWithUnit(holder.effort, kind: holder.kind), size: 19)
                    .foregroundStyle(IronroadStyle.cream)
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBronze, cornerRadius: 5, seed: 3_420)
        }
    }
}
