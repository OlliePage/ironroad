import IronroadCore
import SwiftUI

struct PhoneSmallCelebrationToast: View {
    let notice: SmallCelebrationNotice

    var body: some View {
        HStack(spacing: 9) {
            Group {
                switch notice.icon {
                case .skill(let skill): SkillIcon(skill: skill)
                case .asset(let name): Image(name).resizable().interpolation(.none).scaledToFit()
                }
            }
            .frame(width: 29, height: 29)
            Text(notice.text)
                .font(IronroadStyle.gameFont(size: 17))
                .foregroundStyle(IronroadStyle.figure)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14).padding(.vertical, 7)
        .frame(maxWidth: .infinity)
        .stoneSurface(IronroadStyle.phoneSelectedTile, border: IronroadStyle.phoneBronze,
                      cornerRadius: 22, seed: 9_650, shadow: true)
        .overlay(alignment: .trailing) {
            HStack(spacing: 4) {
                Rectangle().frame(width: 3, height: 3)
                Rectangle().frame(width: 2, height: 2).offset(y: -5)
            }
            .foregroundStyle(IronroadStyle.levelUp).offset(x: 7, y: -4)
        }
        .allowsHitTesting(false)
        .accessibilityIdentifier("phone.celebration.small")
    }
}

/// No initial replay of a store's last event on mount. The mutation itself
/// must publish a new current-configuration notice while this overlay is active.
struct PhoneEquipmentToastOverlay: View {
    @ObservedObject var equipment: PhoneEquipmentViewModel
    @ObservedObject var bag: PhoneBagStore
    @ObservedObject var settings: ConnectionSettings
    let mayPresent: Bool
    @Environment(\.scenePhase) private var scenePhase
    @State private var presentation = SmallCelebrationPresentation()

    var body: some View {
        Group {
            if let notice = presentation.current, mayPresent {
                PhoneSmallCelebrationToast(notice: notice)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: presentation.current?.id)
        .onChange(of: equipment.lastSmallCelebration) { _, notice in receive(notice) }
        .onChange(of: bag.lastSmallCelebration) { _, notice in receive(notice) }
        .onChange(of: settings.configurationVersion) { _, _ in presentation.reset() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { presentation.suspend() } }
        .onChange(of: mayPresent) { _, allowed in if !allowed { presentation.suspend() } }
        .task(id: presentation.current?.id) {
            guard let id = presentation.current?.id else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            presentation.dismiss(id: id)
        }
        .allowsHitTesting(false)
    }

    private func receive(_ notice: SmallCelebrationNotice?) {
        guard let notice else { return }
        presentation.present(notice, configurationVersion: settings.configurationVersion,
                             isActive: scenePhase == .active && mayPresent)
    }
}
