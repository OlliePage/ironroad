import IronroadCore
import SwiftUI

/// One painting contains three equally tall scenes. Clip each one before
/// drawing the nameplate so a short banner never shows a neighbouring panel.
struct RookScenePicture: View {
    let scene: RookLine.Scene
    let height: CGFloat?

    private var index: CGFloat {
        switch scene {
        case .offer: 0
        case .payback: 1
        case .encore: 2
        }
    }

    var body: some View {
        Color.clear
            .aspectRatio(height == nil ? 402 / 291.0 : nil, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .overlay {
                GeometryReader { proxy in
                    let width = max(proxy.size.width, proxy.size.height * 450 / 291)
                    let panel = width * 2 / 3
                    // Leave Rook's eyes and the book in view in the short invitation.
                    let top = min(panel * 0.055, (panel - proxy.size.height) * 0.28)
                    Image("RookAtPractice")
                        .resizable()
                        .frame(width: width, height: width * 2)
                        .offset(x: (proxy.size.width - width) / 2, y: -index * panel - top)
                }
                .clipped()
            }
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [.clear, Color.black.opacity(0.38)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 46)
            }
            .overlay(alignment: .top) { Color(hex: 0x856745).frame(height: 1) }
    }
}

struct RookConversation: View {
    let line: RookLine
    var pictureHeight: CGFloat?
    var name = RowRivalInstant.name
    private var compact: Bool { (pictureHeight ?? 291) <= 170 }
    private let plum = Color(hex: 0xF1CBFA)

    var body: some View {
        VStack(spacing: 0) {
            if compact, let height = pictureHeight {
                ViewThatFits(in: .horizontal) {
                    // In a wide invitation keep the whole painting beside
                    // the words. Stretching it across the page cuts his face.
                    HStack(spacing: 0) {
                        RookScenePicture(scene: line.scene, height: height)
                            .frame(width: height * 450 / 291)
                        dialogue(beside: true)
                            .frame(minWidth: 266, idealWidth: 266, maxWidth: .infinity)
                    }
                    stacked
                }
            } else {
                stacked
            }
            if let weight = line.benchKilograms { encore(weight) }
        }
        .accessibilityIdentifier("train.rook.conversation")
    }

    private var stacked: some View {
        VStack(spacing: 0) {
            RookScenePicture(scene: line.scene, height: pictureHeight)
            dialogue(beside: false)
        }
    }

    private func dialogue(beside: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 5 : 14) {
            IronroadStyle.wordsText(line.headline, size: compact ? 22 : 28)
            IronroadStyle.wordsText(line.detail, size: compact ? 20 : 24)
        }
        .foregroundStyle(IronroadStyle.cream)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, compact ? 12 : 20)
        .padding(.top, beside ? 42 : compact ? 20 : 30)
        .padding(.bottom, compact ? 8 : 22)
        .frame(maxWidth: .infinity, minHeight: beside ? pictureHeight : (compact ? nil : 168), alignment: .leading)
        .background(LinearGradient(colors: [Color(hex: 0x30202A), Color(hex: 0x21181C)],
                                   startPoint: .top, endPoint: .bottom))
        .overlay(alignment: .top) { Color(hex: 0xA78258).frame(height: 1.5) }
        .overlay(alignment: .bottom) { Color(hex: 0x89634C).frame(height: 1) }
        .overlay(alignment: .topLeading) {
            Text(name)
                .font(IronroadStyle.gameFont(size: compact ? 20 : 24))
                .foregroundStyle(plum)
                .frame(width: compact ? 72 : 86, height: compact ? 28 : 34)
                .background {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(Color(hex: 0x33212E))
                        .strokeBorder(Color(hex: 0xB99568), lineWidth: 1.5)
                }
                .padding(.leading, compact ? 12 : 17)
                .offset(y: beside ? 9 : compact ? -14 : -17)
        }
    }

    /// The reveal at the inn is earned only for a verified five by five.
    private func encore(_ kilograms: Double) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                TrainExerciseArt(templateID: "79D0BB3A").frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(name)’s bench press")
                        .font(IronroadStyle.gameFont(size: 23))
                        .foregroundStyle(plum)
                    Text(KilogramCopy.liftedKilograms(kilograms))
                        .font(IronroadStyle.gameFont(size: 20))
                        .foregroundStyle(IronroadStyle.cream)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                ForEach(1...5, id: \.self) { number in
                    VStack(spacing: 1) {
                        Text("Set \(number)").font(IronroadStyle.gameFont(size: 17)).foregroundStyle(Color(hex: 0xB3C3A5))
                        Text("5").font(IronroadStyle.gameFont(size: 29))
                            .foregroundStyle(number == 5 ? TrainPalette.good : IronroadStyle.cream)
                    }
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .background {
                        RoundedRectangle(cornerRadius: 7)
                            .fill(Color(hex: 0x1B291A))
                            .strokeBorder(Color(hex: 0x3C6343), lineWidth: 1.4)
                    }
                }
            }
        }
        .padding(16)
    }
}

struct RookChoices: View {
    let line: RookLine
    let reply: (RookReply) -> Void

    var body: some View {
        HStack(spacing: 10) {
            ForEach(line.replies, id: \.rawValue) { choice in
                let button = Button(choice.title) { reply(choice) }
                    .accessibilityIdentifier("train.rook.reply.\(choice.rawValue)")
                if choice == line.replies.last {
                    button.buttonStyle(TrainStartButtonStyle(height: 56, text: 24))
                } else {
                    button.buttonStyle(TrainQuietButtonStyle(height: 56, text: 24))
                }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }
}
