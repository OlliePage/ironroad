import IronroadCore
import SwiftUI

// What Settings is made of, on iPhone and iPad alike: its cards, its rows and its one switch.

extension View {
    /// The dark card that rows and words stand on, over the castle gate.
    func settingsSurface() -> some View {
        background(Color(hex: 0x0C0C09).opacity(0.8), in: RoundedRectangle(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6).strokeBorder(SettingsDivider.bronze.opacity(0.62), lineWidth: 1).allowsHitTesting(false)
            }
    }
}

struct SettingsDivider: View {
    static let bronze = Color(hex: 0x8B6A35)
    var body: some View { Rectangle().fill(Self.bronze.opacity(0.28)).frame(height: 1) }
}

/// Rows one under the other on a card, with a line between them.
struct SettingsCard<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        Group(subviews: content()) { rows in
            if !rows.isEmpty {
                VStack(spacing: 0) {
                    ForEach(rows) { row in
                        if row.id != rows.first?.id { SettingsDivider() }
                        row
                    }
                }
                .settingsSurface()
            }
        }
    }
}

struct SettingsHeading: View {
    let words: String
    init(_ words: String) { self.words = words }

    var body: some View {
        IronroadStyle.wordsText(words, size: 18).foregroundStyle(IronroadStyle.header)
            .padding(.horizontal, 4).padding(.top, 16).padding(.bottom, 7)
    }
}

/// A row's symbol and words.
struct SettingsRowLabel: View {
    let title: String
    var detail: String?
    let symbol: String
    /// What went wrong, where the finger just was.
    var problem: String?
    var isChosen = false
    /// Beside a value, which gives way first.
    var keepsOneLine = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 20, weight: .regular))
                .foregroundStyle(IronroadStyle.header).frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                IronroadStyle.wordsText(title, size: 22).foregroundStyle(isChosen ? IronroadStyle.figure : IronroadStyle.cream)
                    .fixedSize(horizontal: keepsOneLine, vertical: true)
                if let detail { IronroadStyle.wordsText(detail, size: 17).foregroundStyle(IronroadStyle.muted) }
                if let problem { IronroadStyle.wordsText(problem, size: 17).foregroundStyle(IronroadStyle.decayText) }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A row that opens a page, with what the page stands at.
struct SettingsLinkRow: View {
    let title: String
    var detail: String?
    let symbol: String
    var value: String?
    let identifier: String
    var height: CGFloat = 50
    /// On iPad, the row whose page is open beside the list, `gap` away.
    var isChosen = false
    var gap: CGFloat = 0
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                SettingsRowLabel(title: title, detail: detail, symbol: symbol, isChosen: isChosen, keepsOneLine: value != nil)
                if let value {
                    IronroadStyle.wordsText(value, size: 18).foregroundStyle(IronroadStyle.figure)
                        .lineLimit(1).fixedSize(horizontal: false, vertical: true)
                }
                PhoneLinkChevron().foregroundStyle(IronroadStyle.header)
            }
            .padding(.vertical, 7).padding(.leading, 10).padding(.trailing, 14)
            .frame(minHeight: height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padHover()
        .settingsChosen(isChosen, gap: gap)
        .accessibilityIdentifier(identifier)
    }
}

extension View {
    /// The lit row of an iPad's list, joined to the page it opened.
    func settingsChosen(_ isChosen: Bool, gap: CGFloat) -> some View {
        background(isChosen ? Color(red: 0.14, green: 0.16, blue: 0.12) : .clear, in: RoundedRectangle(cornerRadius: 7))
            .padChosen(isChosen, joins: .trailing, gap: gap)
    }
}

/// A row that works on the spot.
struct SettingsSwitchRow: View {
    let title: String
    var detail: String?
    let symbol: String
    var problem: String?
    let identifier: String
    var height: CGFloat = 54
    let isOn: Binding<Bool>

    var body: some View {
        Toggle(isOn: isOn) { SettingsRowLabel(title: title, detail: detail, symbol: symbol, problem: problem) }
            .toggleStyle(SettingsSwitchStyle())
            .padding(.vertical, 5).padding(.leading, 10).padding(.trailing, 12)
            .frame(minHeight: height)
            .accessibilityIdentifier(identifier)
    }
}

/// The one switch of the app's pages: green when it is on, near black when it is off,
/// its knob sliding from end to end.
struct SettingsSwitchStyle: ToggleStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let isOn = configuration.isOn
        HStack(spacing: 10) {
            configuration.label.frame(maxWidth: .infinity, alignment: .leading)
            Button { configuration.isOn.toggle() } label: {
                RoundedRectangle(cornerRadius: 17)
                    .fill(Color(hex: isOn ? 0x2F8F56 : 0x1A150D))
                    .strokeBorder(Color(hex: 0x6D5A38), lineWidth: 2)
                    .overlay(alignment: .leading) {
                        Circle().fill(IronroadStyle.cream).frame(width: 24, height: 24).offset(x: isOn ? 28 : 4)
                    }
                    .frame(width: 56, height: 32)
                    .animation(.easeInOut(duration: 0.2), value: isOn)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(isEnabled ? 1 : 0.5)
            .padHover(cornerRadius: 22)
        }
    }
}

/// Follows a store that may not be running, so that a page need not ask twice.
struct Following<Store: ObservableObject, Content: View>: View {
    let store: Store?
    @ViewBuilder let content: (Store?) -> Content

    init(_ store: Store?, @ViewBuilder content: @escaping (Store?) -> Content) {
        self.store = store
        self.content = content
    }

    var body: some View { if let store { Watched(store: store, content: content) } else { content(nil) } }

    private struct Watched: View {
        @ObservedObject var store: Store
        let content: (Store?) -> Content
        var body: some View { content(store) }
    }
}

// MARK: - The list

/// Every row of Settings in its card, and the version at the foot. An iPhone
/// has it as a page, and an iPad down its left side.
struct SettingsRows: View {
    let screen: SettingsScreen
    let form: SettingsForm
    let list: SettingsList
    /// What an iPad has open beside it. Nil on an iPhone.
    var pad: (layout: SettingsPadLayout, shown: SettingsPage)?
    /// Where the lit row ends.
    var litFoot: (CGFloat) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NotSentYetNotice()
            ForEach(list.sections) { section in
                if section.rows == [.page(.connectors)] { rowView(.page(.connectors)) } else {
                    if !section.title.isEmpty { SettingsHeading(section.title) }
                    else { Color.clear.frame(height: 14) }
                    // Not `SettingsCard`: the lit row's neck must lie over the rows after it.
                    VStack(spacing: 0) {
                        ForEach(section.rows, id: \.self) { row in
                            if row != section.rows.first { SettingsDivider() }
                            rowView(row)
                        }
                    }
                    .settingsSurface()
                }
            }
            VStack(alignment: .leading, spacing: 5) {
                IronroadStyle.numberText(AppBuildInfo.current.releaseLabel, size: 16)
                IronroadStyle.numberText(AppBuildInfo.current.buildLabel, size: 14)
                IronroadStyle.wordsText(SettingsCopy.fontCredit, size: 14)
            }
            .foregroundStyle(IronroadStyle.muted)
            .padding(.horizontal, 4).padding(.top, 18)
            .contentShape(Rectangle())
            .onTapGesture { form.tapBuildNumber() }
            .accessibilityIdentifier("phone.settings.app-version")
            if let note = form.developerNote {
                PadSettingsWords(note, size: 15, colour: IronroadStyle.muted).padding(.horizontal, 4).padding(.top, 8)
            }
            #if DEBUG
            SettingsCard { rowView(.page(.avatarLab)) }.padding(.top, 14)
            #endif
        }
    }

    private func rowView(_ row: SettingsRow) -> some View {
        let isLit = pad.map { row == .page($0.shown.path[0]) } ?? false
        return line(row, isLit: isLit)
            // A little over the row's own height, or an iPad's list would stop with it in the fade at the page's foot.
            .background { Color.clear.padding(.vertical, -24).id(row) }
            .onGeometryChange(for: CGFloat?.self) { isLit ? $0.frame(in: .named(PadSettingsList.space)).maxY : nil } action: { foot in
                if let foot { litFoot(foot) }
            }
            .zIndex(isLit ? 1 : 0)
    }

    @ViewBuilder
    private func line(_ row: SettingsRow, isLit: Bool) -> some View {
        switch row {
        case .page(.connectors): ConnectorsRow(connectors: screen.connectors, isChosen: isLit, gap: pad?.layout.gap ?? 0) { form.chosen = .connectors }
        case .page(.fadingSpeed):
            Following(screen.fadingSpeedStore) { store in link(.fadingSpeed, value: store?.speed.map(SettingsCopy.fadingName), isLit: isLit) }
                .task { await screen.fadingSpeedStore?.refresh() }
        case .page(.name): link(.name, value: screen.friends?.friends?.name, isLit: isLit)
        case .page(.whatsNew): link(.whatsNew, value: ReleaseLog.current.releases.first.map { $0.label ?? $0.displayDate }, isLit: isLit)
        case .page(let page): link(page, isLit: isLit)
        case .pause: if let store = screen.decayPauseStore { SettingsPauseRow(store: store, height: switchHeight) }
        case .sound: SettingsSoundRow(settings: screen.settings, height: pad?.layout.rowHeight ?? 50)
        case .vibration: VibrationRow()
        case .lockScreenPanel: if let panel = screen.lockScreenPanel { SettingsLockScreenPanelRow(panel: panel, height: switchHeight) }
        }
    }

    private var switchHeight: CGFloat { pad?.layout.rowHeight ?? 54 }

    private func link(_ page: SettingsPage, value: String? = nil, isLit: Bool) -> some View {
        SettingsLinkRow(title: page.rowTitle, symbol: page.symbol, value: value, identifier: "phone.settings.\(page.rawValue)",
                        height: pad?.layout.rowHeight ?? 50, isChosen: isLit, gap: pad?.layout.gap ?? 0) { form.chosen = page }
    }
}

/// One app-wide Sound choice, off until it is switched on. The paired Watch
/// receives it with the rest of what the iPhone tells it.
private struct SettingsSoundRow: View {
    @ObservedObject var settings: ConnectionSettings
    let height: CGFloat

    var body: some View {
        SettingsSwitchRow(title: DiaryCopy.celebrationSoundsSetting, symbol: "sparkles", identifier: "phone.settings.celebration-sounds",
                          height: height, isOn: Binding(get: { settings.soundsEnabled }, set: settings.setSoundsEnabled))
    }
}

/// The server-confirmed pause of every skill's atrophy. Workouts and rewards
/// continue.
struct SettingsPauseRow: View {
    @ObservedObject var store: PhoneDecayPauseStore
    let height: CGFloat

    var body: some View {
        // It says so by itself when the pause runs out.
        TimelineView(.everyMinute) { context in
            SettingsSwitchRow(title: SettingsCopy.pauseTitle, detail: Self.detail(store.snapshot, store.presentation(at: context.date)),
                              symbol: "pause.circle", problem: store.errorMessage, identifier: "phone.settings.decay.toggle", height: height,
                              isOn: Binding(get: { store.snapshot?.active != nil }, set: { paused in
                                  Task { if paused { await store.start() } else { await store.end() } }
                              }))
        }
        .disabled(store.isSaving)
        .task { await store.refresh() }
    }

    static func detail(_ snapshot: DecayPauseStatePayload?, _ pause: DecayPausePresentation) -> String {
        guard snapshot?.active != nil, let deadline = pause.deadline else {
            return SettingsCopy.allowance(remainingSeconds: snapshot?.remainingSeconds, of: snapshot?.allowanceSeconds)
        }
        let date = deadline.formatted(.dateTime.day().month(.wide).hour().minute())
        if !pause.isClosed { return "Pause protection ended at \(date). Connect to check your allowance." }
        return pause.isConfirmed ? "Paused until \(date)" : "Last known pause until \(date)"
    }
}
