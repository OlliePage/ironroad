import IronroadCore
import SwiftUI

/// START was pressed with a machine near and none joined, so it asks (Ollie, 29 December 2026). The workout begins by itself
/// as the machine answers, from 0 m, and one press begins it without.
struct MachineStartQuestion: View {
    let session: MachineSession
    let start: () -> Void

    private var hasMany: Bool { session.offered.count > 1 }

    private var title: String { session.blockedBy.map(MachineCopy.words) ?? session.foundWords ?? MachineCopy.looking }

    var body: some View {
        VStack(spacing: 0) {
            words(title, size: 28, IronroadStyle.cream).padding(.top, 18).accessibilityIdentifier("train.start.near")
            if let note = session.noteWords {
                words(note, size: 20, IronroadStyle.lagging).padding(.top, 10).accessibilityIdentifier("train.start.note")
            }
            // Four of them, and the rest scroll.
            if hasMany { MachineRows(session: session, rows: session.offered).frame(height: min(272, CGFloat(session.offered.count) * 70 - 8)).padding(.top, 18) }
            VStack(spacing: 12) {
                if !hasMany, session.blockedBy == nil, let only = session.offered.first {
                    Button(session.isHeld ? MachineCopy.joining : MachineCopy.joinAndStart) { session.pick(only.id) }
                        .buttonStyle(TrainStartButtonStyle(height: 60, text: 24))
                        .disabled(session.isHeld)
                        .accessibilityIdentifier("train.start.join")
                }
                Button(hasMany ? MachineCopy.startWithoutOne : MachineCopy.startWithoutIt) {
                    session.letGo()
                    start()
                }
                .buttonStyle(TrainQuietButtonStyle(height: 60, text: 24))
                .accessibilityIdentifier("train.start.without")
            }
            .padding(.top, hasMany ? 14 : 24)
            // Another found while it asks moves them, and must not be joined by the finger that was on its way.
            .modifier(TapsOnceStill())
            .id(session.offered.count)
        }
        // Not before it has said that it is the right sort: a refusal is said here, and nothing has begun.
        .onChange(of: session.isRight) { _, isRight in if isRight { start() } }
        .containerIdentifier("train.panel.start")
    }

    private func words(_ words: String, size: CGFloat, _ colour: Color) -> some View {
        IronroadStyle.wordsText(words, size: size)
            .font(IronroadStyle.gameFont(size: size))
            .foregroundStyle(colour)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }
}
