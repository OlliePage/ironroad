import IronroadCore
import SwiftUI

/// Settings on iPad: the list on the left, what is chosen in it on the right.
struct PadSettingsPage: View {
    /// The iPhone's screen, with every store it was given. It is drawn itself
    /// when the page is too narrow for two panes.
    let screen: SettingsScreen
    let form: SettingsForm
    /// Changes each time Settings is opened afresh.
    let presentation: UUID
    /// False while another tab is in front, when this page is only kept.
    let isActive: Bool
    @ObservedObject private var settings: ConnectionSettings

    init(screen: SettingsScreen, form: SettingsForm, presentation: UUID, isActive: Bool) {
        #if DEBUG
        self.screen = form.samples?.screen(in: screen, form: form) ?? screen
        #else
        self.screen = screen
        #endif
        self.form = form
        self.presentation = presentation
        self.isActive = isActive
        settings = screen.settings
    }

    var body: some View {
        GeometryReader { proxy in
            let list = screen.list
            if form.chosen == .wiki, let wiki = screen.wiki {
                wiki
            } else if let layout = SettingsPadLayout(size: proxy.size, rows: list.sections.reduce(0) { $0 + $1.rows.count }) {
                PadSettingsPanes(screen: screen, form: form, list: list, layout: layout,
                                 // The shell fades the last of the page, which would eat the pane's own edge.
                                 height: max(0, proxy.size.height - ShellChrome.fadeHeight),
                                 shown: form.chosen ?? list.first(isConnected: settings.configuration != nil),
                                 isActive: isActive)
            } else {
                screen
            }
        }
        // Again whenever Notifications comes to the front, for the iPhone may have changed them.
        .task(id: "\(presentation)-\(settings.configurationVersion)-\(isActive && form.chosen == .notifications)") {
            #if DEBUG
            await form.samples?.start()
            #endif
            await screen.readAlerts()
        }
        // Both may have been changed on the player's iPhone.
        .task(id: isActive) {
            guard isActive else { return }
            await screen.fadingSpeedStore?.refresh()
            await screen.hevySwitch?.refresh()
            await screen.decayPauseStore?.refresh()
        }
        .padRefreshes(isActive) {
            await screen.readAlerts()
            await screen.fadingSpeedStore?.refresh()
            await screen.hevySwitch?.refresh()
            await screen.decayPauseStore?.refresh()
        }
        .onChange(of: isActive) { if !isActive { form.putAway() } }
        .transaction { $0.animation = nil }
    }
}

private struct PadSettingsPanes: View {
    let screen: SettingsScreen
    let form: SettingsForm
    let list: SettingsList
    let layout: SettingsPadLayout
    let height: CGFloat
    let shown: SettingsPage
    let isActive: Bool
    /// The foot of the chosen row, so the pane is tall enough to be joined to it.
    @State private var chosenFoot: CGFloat = 0

    /// The list's scroll covers the gap as well, or its edge would cut the
    /// neck between the chosen row and the pane.
    private var overlap: CGFloat { 2 * PadPanes.outlineWidth }

    var body: some View {
        HStack(alignment: .top, spacing: -overlap) {
            PadSettingsList(screen: screen, form: form, list: list, layout: layout, shown: shown, chosenFoot: $chosenFoot)
                .frame(width: layout.listWidth + layout.gap + overlap)
                .zIndex(1)
            PadSettingsDetail(screen: screen, form: form, page: shown, layout: layout,
                              least: min(height, max(0, chosenFoot + 14)), most: height)
                .frame(width: layout.paneWidth)
                // Each page starts at its own top, not where the last was scrolled to.
                .id(shown)
        }
        .coordinateSpace(.named(PadSettingsList.space))
        .padPageKeys(isActive) { shortcuts }
        .containerIdentifier("pad.settings")
    }

    @ViewBuilder
    private var shortcuts: some View {
        Button("") { move(-1) }.keyboardShortcut(.upArrow, modifiers: [])
        Button("") { move(1) }.keyboardShortcut(.downArrow, modifiers: [])
    }

    private func move(_ steps: Int) {
        if let page = list.page(steps, from: shown) { form.chosen = page }
    }
}

struct PadSettingsList: View {
    nonisolated static let space = "pad.settings"

    let screen: SettingsScreen
    let form: SettingsForm
    let list: SettingsList
    let layout: SettingsPadLayout
    let shown: SettingsPage
    @Binding var chosenFoot: CGFloat

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                SettingsRows(screen: screen, form: form, list: list, pad: (layout, shown), litFoot: { chosenFoot = $0 })
                .frame(width: layout.listWidth)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityIdentifier("phone.settings.screen")
            // Opening on a row far down puts it well inside the list. After that
            // the list moves only for a row the arrow keys took out of sight.
            .onAppear { scroll.scrollTo(SettingsRow.page(shown.path[0]), anchor: .center) }
            .onChange(of: shown) { _, page in scroll.scrollTo(SettingsRow.page(page.path[0])) }
        }
    }
}
