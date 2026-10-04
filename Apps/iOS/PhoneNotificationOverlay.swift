import IronroadCore
import SwiftUI

struct PhoneNotificationOverlay: View {
    @ObservedObject var inbox: PhoneOutcomeInbox
    let showsBell: Bool
    let topInset: CGFloat
    let availableHeight: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if inbox.isShowingInbox {
                Color.black.opacity(0.45).ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { inbox.isShowingInbox = false }
                    .accessibilityLabel("Dismiss notifications")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("phone.notifications.dismiss")
                panel
                    .frame(maxWidth: 390)
                    .frame(height: min(availableHeight, max(280,
                        min(540, 140 + CGFloat(inbox.notifications.count) * 130))))
                    .padding(.horizontal, 12)
                    .padding(.top, topInset + 48)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.94, anchor: .topTrailing).combined(with: .opacity))
            }
            if showsBell || inbox.isShowingInbox {
                Button { inbox.isShowingInbox.toggle() } label: {
                    Image(systemName: inbox.isShowingInbox ? "bell.fill" : "bell")
                        .font(.system(size: 23, weight: .regular))
                        .foregroundStyle(IronroadStyle.cream)
                        .frame(width: 44, height: 44)
                        .overlay(alignment: .topTrailing) {
                            if inbox.unreadNotificationCount > 0 {
                                PhoneOutcomeCountBadge(count: inbox.unreadNotificationCount)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Notifications")
                .accessibilityValue("\(inbox.unreadNotificationCount) unread")
                .accessibilityIdentifier("phone.notifications.bell")
                .padding(.top, topInset).padding(.trailing, 16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .accessibilityElement(children: .contain)
        .animation(.easeOut(duration: reduceMotion ? 0.1 : 0.22), value: inbox.isShowingInbox)
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("NOTIFICATIONS").font(IronroadStyle.gameFont(size: 26))
                .foregroundStyle(IronroadStyle.figure).padding(.top, 17)
                .accessibilityAddTraits(.isHeader)
            Text(inbox.unreadNotificationCount == 0 ? "You're up to date" : "\(inbox.unreadNotificationCount) unread")
                .font(.system(size: 12)).foregroundStyle(IronroadStyle.muted).padding(.top, 3)
            HStack {
                Button { inbox.markAllNotificationsRead() } label: {
                    Text("Mark all as read").frame(minHeight: 44)
                }
                    .disabled(inbox.unreadNotificationCount == 0)
                    .accessibilityIdentifier("phone.notifications.mark-all-read")
                Spacer()
                Button { inbox.clearNotifications() } label: {
                    Text("Clear all").frame(minHeight: 44)
                }
                    .disabled(inbox.notifications.isEmpty)
                    .accessibilityIdentifier("phone.notifications.clear-all")
            }
            .font(.system(size: 12)).tint(IronroadStyle.cream)
            .frame(minHeight: 44)
            Divider().overlay(IronroadStyle.phoneBronze.opacity(0.5))
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if inbox.notifications.isEmpty {
                        VStack(spacing: 14) {
                            Image(systemName: "bell").font(.system(size: 30))
                            Text("All clear").font(IronroadStyle.gameFont(size: 23))
                        }
                        .foregroundStyle(IronroadStyle.muted)
                        .frame(maxWidth: .infinity, minHeight: 155)
                    }
                    ForEach(inbox.notifications) { item in
                        notificationRow(item)
                    }
                }
            }
            .scrollIndicators(.hidden)
            if inbox.canUndoClear {
                HStack {
                    Text("Notifications cleared")
                    Spacer()
                    Button("Undo") { inbox.undoClearNotifications() }
                        .accessibilityIdentifier("phone.notifications.undo")
                }.font(.system(size: 12)).padding(.vertical, 12)
            }
            if let message = inbox.notificationHistoryError {
                Text(message).font(.system(size: 12)).padding(.vertical, 8)
            }
        }
        .padding(.horizontal, 17).padding(.bottom, 10)
        .background(LinearGradient(colors: [Color(red: 0.188, green: 0.2, blue: 0.16),
            Color(red: 0.14, green: 0.16, blue: 0.12)], startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).stroke(IronroadStyle.phoneBronze, lineWidth: 1) }
        .shadow(color: .black.opacity(0.6), radius: 20, y: 12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.notifications.panel")
        .accessibilityAction(.escape) { inbox.isShowingInbox = false }
    }

    /// A raised-level row shows the same congratulations as its banners and
    /// pushes, led by the biggest gain. The stored aggregate title counts
    /// levels, which Ollie rejected as noise; other rows keep their stored copy.
    private func rowCopy(_ item: ProgressionInboxItem) -> PhoneLevelUpSequence.HistoryCopy {
        let gains = PhoneLevelUpSequence.gains(in: item)
        if item.presentation.category == .levelUp, let copy = PhoneLevelUpSequence.historyCopy(for: gains) {
            return copy
        }
        return .init(title: item.presentation.title, headline: item.presentation.body, others: nil, power: nil,
                     icon: .token(item.presentation.iconToken))
    }

    private func notificationRow(_ item: ProgressionInboxItem) -> some View {
        let isRead = inbox.notificationHistory.readIDs.contains(item.id)
        let copy = rowCopy(item)
        return Button { inbox.openNotification(item) } label: {
            HStack(spacing: 12) {
                rowIcon(copy.icon).frame(width: 40, height: 40)
                    .opacity(isRead ? 0.7 : 1).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(copy.title).font(IronroadStyle.gameFont(size: 19))
                        .foregroundStyle(isRead ? IronroadStyle.muted : IronroadStyle.cream)
                    Text(copy.headline).font(.system(size: 12))
                        .foregroundStyle(IronroadStyle.cream).fixedSize(horizontal: false, vertical: true)
                    if let others = copy.others {
                        Text(others).font(.system(size: 12)).lineLimit(2)
                            .foregroundStyle(IronroadStyle.cream).fixedSize(horizontal: false, vertical: true)
                    }
                    if let power = copy.power {
                        Text(power).font(.system(size: 12))
                            .foregroundStyle(IronroadStyle.cream).fixedSize(horizontal: false, vertical: true)
                    }
                    Text(item.finalizedAt, format: .dateTime.month(.abbreviated).day().hour().minute())
                        .font(.system(size: 10)).foregroundStyle(IronroadStyle.muted)
                }
                Spacer(minLength: 0)
                Circle().fill(IronroadStyle.figure).frame(width: 5, height: 5).opacity(isRead ? 0 : 1)
            }
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) { Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.25)).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(copy.spoken + " " + item.finalizedAt.formatted(.dateTime.month(.abbreviated).day().hour().minute()))
        .accessibilityValue(isRead ? "Read" : "Unread")
        .accessibilityIdentifier("phone.notifications.entry." + item.id)
    }

    @ViewBuilder
    private func rowIcon(_ icon: PhoneLevelUpSequence.HistoryIcon) -> some View {
        switch icon {
        case .token(let token):
            PhoneOutcomeIcon(token: token)
        case .levels:
            Image("NavSkills").resizable().interpolation(.none).scaledToFit()
        }
    }
}
