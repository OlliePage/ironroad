import IronroadCore
import SwiftUI

struct PhoneNotificationOverlay: View {
    @ObservedObject var inbox: PhoneOutcomeInbox
    let showsBell: Bool
    let topInset: CGFloat
    var trailingInset: CGFloat = 16
    let availableHeight: CGFloat
    @Environment(\.shellLayout) private var layout
    private var isPad: Bool { layout.style == .pad }

    @State private var contentHeight: CGFloat = 155
    @State private var headerHeight: CGFloat = 83
    @State private var footerHeight: CGFloat = 0

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topTrailing) {
                if inbox.isShowingInbox {
                    if isPad {
                        veil(in: geometry.size)
                    } else {
                        Color.black.opacity(0.45).ignoresSafeArea()
                            .contentShape(Rectangle())
                            .onTapGesture { inbox.isShowingInbox = false }
                            .accessibilityIdentifier("phone.notifications.dismiss")
                    }
                    panel(maxHeight: isPad ? max(0, layout.panel.maxY - 12 - padTop)
                        : max(0, min(availableHeight, geometry.size.height - topInset - 48)))
                        .frame(maxWidth: isPad ? min(400, padRight - layout.panel.minX - 6) : 390)
                        .overlay(alignment: .topTrailing) {
                            if isPad {
                                PadBellPointer().offset(x: layout.bell.x - padRight + 10, y: -PadBellPointer.height)
                            }
                        }
                        .padding(.leading, isPad ? 0 : 12)
                        .padding(.trailing, isPad ? max(0, geometry.size.width - padRight) : 12)
                        .padding(.top, isPad ? padTop : topInset + 48)
                        .transition(.scale(scale: 0.94, anchor: .topTrailing).combined(with: .opacity))
                }
                if showsBell || inbox.isShowingInbox {
                    Button { inbox.isShowingInbox.toggle() } label: {
                        Image(systemName: inbox.isShowingInbox ? "bell.fill" : "bell")
                            .font(.system(size: 23, weight: .regular))
                            .foregroundStyle(IronroadStyle.cream)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                            .overlay(alignment: .topTrailing) {
                                if inbox.unreadNotificationCount > 0 {
                                    PhoneOutcomeCountBadge(count: inbox.unreadNotificationCount)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .padHover()
                    .accessibilityIdentifier("phone.notifications.bell")
                    .padding(.top, topInset).padding(.trailing, trailingInset)
                    .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .animation(.easeOut(duration: 0.22), value: inbox.isShowingInbox)
            // It stands over the page, so it waits until the page is under it,
            // and goes before the page does.
            .animation(showsBell ? .easeOut(duration: 0.12).delay(0.24) : .easeOut(duration: 0.04), value: showsBell)
        }
    }

    /// Over the page and no further: the rail beside it still changes tab.
    private func veil(in shell: CGSize) -> some View {
        let page = layout.panel.insetBy(dx: PadPanes.outlineWidth, dy: PadPanes.outlineWidth)
        return Button { inbox.isShowingInbox = false } label: {
            RoundedRectangle(cornerRadius: PhoneShellOverlayLayout.cornerRadius)
                .fill(Color.black.opacity(0.3))
                .frame(width: max(0, page.width), height: max(0, page.height))
                .contentShape(Rectangle())
        }
        .buttonStyle(PadVeilButtonStyle())
        .keyboardShortcut(.cancelAction)
        .accessibilityIdentifier("phone.notifications.dismiss")
        .padding(.top, page.minY).padding(.trailing, max(0, shell.width - page.maxX))
        .transition(.opacity)
    }

    /// The iPad's panel hangs from the bell itself, wherever the bell stands.
    private var padRight: CGFloat { min(layout.bell.x + 26, layout.panel.maxX - 6) }
    private var padTop: CGFloat { layout.bell.y + ShellLayout.bellSize / 2 + 8 }

    private func panel(maxHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("NOTIFICATIONS").font(IronroadStyle.gameFont(size: 24))
                        .foregroundStyle(IronroadStyle.figure)
                    Spacer(minLength: 0)
                    Text(inbox.unreadNotificationCount == 0 ? "Up to date" : "\(inbox.unreadNotificationCount) unread")
                        .font(IronroadStyle.font(.label, size: isPad ? PadPanes.Size.caption : 11)).foregroundStyle(IronroadStyle.muted)
                }.padding(.top, 12)
                HStack {
                    Button { inbox.markAllNotificationsRead() } label: {
                        ShellWords("Mark all as read", size: PadPanes.Size.small)
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                        .padHover()
                        .disabled(inbox.unreadNotificationCount == 0)
                        .accessibilityIdentifier("phone.notifications.mark-all-read")
                    Spacer()
                    Button { inbox.clearNotifications() } label: {
                        ShellWords("Clear all", size: PadPanes.Size.small)
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                        .padHover()
                        .disabled(inbox.notifications.isEmpty)
                        .accessibilityIdentifier("phone.notifications.clear-all")
                }
                .font(.system(size: 12)).tint(IronroadStyle.cream)
                .frame(minHeight: 44)
                Divider().overlay(IronroadStyle.phoneBronze.opacity(0.5))
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
            // Measure only a bounded short history. Retained history has no
            // count limit, so long histories fill the available well lazily.
            let longHistory = inbox.notifications.count > 8
            let contentLimit = max(0, maxHeight - headerHeight - footerHeight - 10)
            ScrollView {
                if longHistory {
                    LazyVStack(alignment: .leading, spacing: 0) { entries }
                } else {
                    VStack(alignment: .leading, spacing: 0) { entries }
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                }
            }
            .frame(height: longHistory ? contentLimit : min(contentHeight, contentLimit))
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            VStack(spacing: 0) {
                if inbox.canUndoClear {
                    HStack {
                        ShellWords("Notifications cleared", size: PadPanes.Size.small)
                        Spacer()
                        Button { inbox.undoClearNotifications() } label: {
                            ShellWords("Undo", size: PadPanes.Size.small)
                                .frame(minWidth: isPad ? 44 : nil, minHeight: isPad ? 44 : nil)
                                .contentShape(Rectangle())
                                .padding(.vertical, isPad ? -8 : 0)
                        }
                            .tint(isPad ? IronroadStyle.figure : nil)
                            .padHover()
                            .accessibilityIdentifier("phone.notifications.undo")
                    }.font(.system(size: 12)).padding(.vertical, 12)
                }
                if let message = inbox.notificationHistoryError {
                    if isPad {
                        IronroadStyle.numberText(message, size: PadPanes.Size.small).padding(.vertical, 8)
                    } else {
                        Text(message).font(.system(size: 12)).padding(.vertical, 8)
                    }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footerHeight = $0 }
        }
        .padding(.horizontal, 17).padding(.bottom, 10)
        .background(LinearGradient(colors: [Color(red: 0.188, green: 0.2, blue: 0.16),
            Color(red: 0.14, green: 0.16, blue: 0.12)], startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).stroke(IronroadStyle.phoneBronze, lineWidth: 1) }
        .shadow(color: .black.opacity(0.6), radius: 20, y: 12)
        .containerIdentifier("phone.notifications.panel")
    }

    @ViewBuilder
    private var entries: some View {
        if inbox.notifications.isEmpty {
            VStack(spacing: 14) {
                Image(systemName: "bell").font(.system(size: 30))
                Text("All clear").font(IronroadStyle.gameFont(size: 23))
            }
            .foregroundStyle(IronroadStyle.muted)
            .frame(maxWidth: .infinity, minHeight: 155)
        }
        ForEach(inbox.notifications) { item in notificationRow(item) }
    }

    private func notificationRow(_ item: ProgressionInboxItem) -> some View {
        let isRead = inbox.notificationHistory.readIDs.contains(item.id)
        let gains = PhoneLevelUpSequence.gains(in: item)
        return Button { inbox.openNotification(item) } label: {
            VStack(alignment: .leading, spacing: 8) {
                if item.presentation.category == .levelUp, !gains.isEmpty {
                    HStack(spacing: 7) {
                        unreadDot(isRead: isRead)
                        IronroadStyle.wordsText(heading(of: item), size: isPad ? 20 : 19).font(IronroadStyle.gameFont(size: isPad ? 20 : 19))
                            .foregroundStyle(isRead ? IronroadStyle.muted : IronroadStyle.cream)
                    }
                    PhoneNotificationLevelTiles(gains: gains)
                    // The tiles are the gains alone.
                    if let lost = lost(in: item) { small(lost) }
                } else {
                    HStack(spacing: 12) {
                        PhoneOutcomeIcon(token: item.presentation.iconToken)
                            .frame(width: 40, height: 40).opacity(isRead ? 0.7 : 1)
                        VStack(alignment: .leading, spacing: 5) {
                            IronroadStyle.wordsText(item.presentation.title, size: isPad ? 20 : 19).font(IronroadStyle.gameFont(size: isPad ? 20 : 19))
                                .foregroundStyle(isRead ? IronroadStyle.muted : IronroadStyle.cream)
                            small(item.presentation.body)
                        }
                        Spacer(minLength: 0)
                        unreadDot(isRead: isRead)
                    }
                }
                HStack {
                    ShellWords(item.listedAt.formatted(.dateTime.month(.abbreviated).day().hour().minute()),
                               size: PadPanes.Size.caption)
                        .font(.system(size: 10))
                    Spacer()
                    Image(systemName: "chevron.right").resizable().scaledToFit().frame(width: 11, height: 11)
                }.foregroundStyle(IronroadStyle.muted)
            }
            .padding(.vertical, isPad ? 12 : 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) { Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.25)).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padHover()
        .accessibilityIdentifier("phone.notifications.entry." + item.id)
    }

    private func heading(of item: ProgressionInboxItem) -> String {
        if case .outcome(let outcome) = item { LevelUpNotificationContent.heading(for: outcome) } else { item.presentation.title }
    }

    private func lost(in item: ProgressionInboxItem) -> String? {
        guard case .outcome(let outcome) = item, let falls = outcome.progression?.levelFalls, !falls.isEmpty else { return nil }
        return String(WorkoutOutcomePresenter.levelsLost(falls).dropFirst())
    }

    private func small(_ words: String) -> some View {
        Group {
            if isPad {
                IronroadStyle.numberText(words, size: PadPanes.Size.caption)
            } else {
                Text(words).font(.system(size: 12))
            }
        }
        .foregroundStyle(IronroadStyle.cream).fixedSize(horizontal: false, vertical: true)
    }

    private func unreadDot(isRead: Bool) -> some View {
        Circle().fill(IronroadStyle.figure).frame(width: isPad ? 7 : 5, height: isPad ? 7 : 5).opacity(isRead ? 0 : 1)
    }
}

/// Receipt facts in Stats order. Power stands apart from the skill grid;
/// tiles are part of the enclosing notification's single tap target.
struct PhoneNotificationLevelTiles: View {
    let gains: [PhoneLevelUpSequence.Gain]
    @Environment(\.shellLayout) private var layout
    private var isPad: Bool { layout.style == .pad }

    var body: some View {
        VStack(spacing: 6) {
            let skills = gains.filter { $0.subject.skill != nil }
            if !skills.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(skills, id: \.subject) { gain in
                        if let skill = gain.subject.skill {
                            HStack(spacing: 7) {
                                SkillIcon(skill: skill).frame(width: 34, height: 34)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(skill.displayName).font(IronroadStyle.gameFont(size: isPad ? PadPanes.Size.small : 13))
                                        .foregroundStyle(IronroadStyle.cream)
                                        .fixedSize(horizontal: false, vertical: true)
                                    transition(gain)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: isPad ? 52 : 48, alignment: .leading)
                            .background(tileBackground)
                            .accessibilityIdentifier("phone.notifications.skill." + skill.rawValue)
                        }
                    }
                }
            }
            if let power = gains.first(where: { $0.subject == .fitness }) {
                HStack {
                    Text("Power level").font(IronroadStyle.gameFont(size: isPad ? PadPanes.Size.small : 15))
                        .foregroundStyle(IronroadStyle.cream)
                    Spacer()
                    transition(power)
                }
                .padding(.horizontal, 12).frame(minHeight: isPad ? 40 : 34)
                .background(tileBackground)
                .accessibilityIdentifier("phone.notifications.power")
            }
        }
    }

    private var tileBackground: some View {
        RoundedRectangle(cornerRadius: 5).fill(Color.black.opacity(0.12))
            .overlay { RoundedRectangle(cornerRadius: 5).stroke(IronroadStyle.phoneBronze.opacity(0.8), lineWidth: 1) }
    }

    private func transition(_ gain: PhoneLevelUpSequence.Gain) -> some View {
        (Text("\(gain.before)").foregroundStyle(IronroadStyle.muted)
            + Text(" → ").font(IronroadStyle.font(.label, size: 15)).foregroundStyle(IronroadStyle.muted)
            + Text("\(gain.after)").foregroundStyle(IronroadStyle.figure))
            .font(IronroadStyle.gameFont(size: 19))
            .fixedSize()
    }
}
