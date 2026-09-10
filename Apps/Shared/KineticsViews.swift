import IronroadCore
import SwiftUI

struct KineticCoin: View {
    var body: some View {
        Image("KineticCoin").resizable().interpolation(.none).scaledToFit()
            .accessibilityHidden(true)
    }
}

struct KineticsWalletView: View {
    let wallet: KineticsWallet
    private var walletFontSize: CGFloat {
        #if os(watchOS)
        16
        #else
        21
        #endif
    }
    var body: some View {
        HStack(spacing: 10) {
            #if !os(watchOS)
            KineticCoin().frame(width: 44, height: 44)
                .shadow(color: .orange.opacity(0.3), radius: 7)
            #endif
            VStack(alignment: .leading, spacing: 4) {
                Text("\(wallet.balance.formatted()) Kinetics")
                    .font(IronroadStyle.gameFont(size: walletFontSize)).foregroundStyle(IronroadStyle.figure)
                ProgressView(value: wallet.progress).tint(IronroadStyle.figure)
                Text("\(wallet.progressXP.formatted(.number.precision(.fractionLength(0)))) / 4,000 XP")
                    .font(.system(size: 11)).foregroundStyle(IronroadStyle.cream)
            }
        }
        .padding(10)
        .background(IronroadStyle.well)
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .overlay { RoundedRectangle(cornerRadius: 5).stroke(IronroadStyle.phoneBronze.opacity(0.7)) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(wallet.balance) Kinetics. \(Int(wallet.progressXP)) of 4,000 XP toward the next Kinetic.")
        .accessibilityIdentifier("kinetics.wallet")
    }
}

struct KineticsRewardView: View {
    let receipt: KineticsForgeReceipt
    var animate = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrived = false
    var body: some View {
        VStack(spacing: 7) {
            #if os(watchOS)
            HStack(spacing: 7) {
                KineticCoin().frame(width: 48, height: 48)
                    .shadow(color: .orange.opacity(0.55), radius: 8)
                    .scaleEffect(arrived || !animate || reduceMotion ? 1 : 0.6)
                VStack(alignment: .leading, spacing: 3) {
                    Text(receipt.forged > 0 ? "YOU FORGED" : "FORGE PROGRESS")
                        .font(IronroadStyle.gameFont(size: 13)).foregroundStyle(IronroadStyle.cream)
                    if receipt.forged > 0 {
                        Text("+\(receipt.forged.formatted()) Kinetics")
                            .font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.figure)
                            .minimumScaleFactor(0.6).lineLimit(1)
                    }
                }
            }
            #else
            KineticCoin().frame(width: 84, height: 84)
                .shadow(color: .orange.opacity(0.55), radius: 12)
                .scaleEffect(arrived || !animate || reduceMotion ? 1 : 0.6)
            Text(receipt.forged > 0 ? "YOU FORGED" : "FORGE PROGRESS")
                .font(IronroadStyle.gameFont(size: 17)).foregroundStyle(IronroadStyle.cream)
            if receipt.forged > 0 {
                Text("+\(receipt.forged.formatted()) Kinetics")
                    .font(IronroadStyle.gameFont(size: 25)).foregroundStyle(IronroadStyle.figure)
                    .minimumScaleFactor(0.6).lineLimit(1)
            }
            #endif
            KineticsWalletView(wallet: receipt.walletAfter)
            Text("Balance after this workout")
                .font(.system(size: 10)).foregroundStyle(IronroadStyle.muted)
        }
        .padding(.vertical, 8)
        .task {
            guard !reduceMotion else { arrived = true; return }
            withAnimation(.spring(response: 0.55, dampingFraction: 0.65)) { arrived = true }
        }
        .accessibilityIdentifier("kinetics.reward")
    }
}
