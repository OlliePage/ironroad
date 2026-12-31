import IronroadCore
import SwiftUI

/// Portrait and name belong to the same panel as the words. The optional
/// last row is the rival's upcoming set, kept separate from what he says.
struct RookSpeechBox: View {
    let name: String
    let line: String
    let mood: RookMood
    var setLabel: String?
    var load: String?

    var body: some View {
        let rim = Color(hex: 0xD6AC75)
        let face = RoundedRectangle(cornerRadius: 11)
        HStack(spacing: 13) {
            RookExpression(mood: mood, size: 62)
            VStack(alignment: .leading, spacing: 7) {
                Text(verbatim: line)
                    .font(IronroadStyle.gameFont(size: 22))
                    .foregroundStyle(IronroadStyle.cream)
                    .lineLimit(3).minimumScaleFactor(0.78)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("train.rook.aside")
                if let setLabel, let load {
                    Color(hex: 0x89634C).frame(height: 1)
                    HStack {
                        Text(setLabel).foregroundStyle(Color(hex: 0xD9C6AD))
                        Spacer(minLength: 4)
                        Text(load).foregroundStyle(IronroadStyle.figure)
                            .accessibilityIdentifier("train.road.line")
                    }
                    .font(IronroadStyle.gameFont(size: 19))
                    .lineLimit(1).minimumScaleFactor(0.75)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 15)
        .padding(.top, 22).padding(.bottom, 13)
        .background {
            face.fill(LinearGradient(colors: [Color(hex: 0x392533), Color(hex: 0x21181C)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .strokeBorder(rim, lineWidth: 2)
                .overlay { face.inset(by: 4).stroke(Color(hex: 0x916B49), lineWidth: 1) }
        }
        .overlay(alignment: .topLeading) {
            Text(verbatim: name)
                .font(IronroadStyle.gameFont(size: 21)).foregroundStyle(Color(hex: 0xF1CBFA))
                .lineLimit(1).minimumScaleFactor(0.75)
                .padding(.horizontal, 14)
                .frame(minWidth: 74, maxWidth: 178, minHeight: 30)
                .fixedSize(horizontal: true, vertical: false)
                .background { RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0x33212E)).strokeBorder(rim, lineWidth: 1.5) }
                .padding(.leading, 82).offset(y: -15)
        }
        .padding(.top, 16)
        .shadow(color: .black.opacity(0.45), radius: 4, y: 2)
        .allowsHitTesting(false)
    }
}
