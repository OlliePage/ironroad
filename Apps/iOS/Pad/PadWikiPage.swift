import IronroadCore
import SwiftUI

/// The guide on iPad: its topics always in view, the article beside them, or
/// below them where the page is taller than it is wide.
struct PadWikiPage: View {
    @ObservedObject var skills: SkillGridViewModel
    @Binding var topic: PhoneWikiTopic?
    var showsWorldTopics = false
    var showsMixing = false
    var showsOutfits = false
    /// False while another tab is in front, when this page is only kept.
    let isActive: Bool
    /// The foot of the chosen topic, so the article is tall enough to be joined to it.
    @State private var chosenFoot: CGFloat = 0

    /// Shown before anything is chosen, without being written down: a window
    /// narrowed to an iPhone's goes back to the list of topics.
    private var shown: PhoneWikiTopic { topic ?? .fitness }
    private var topics: [PhoneWikiTopic] { PhoneWikiTopic.shown(withWorld: showsWorldTopics) }
    nonisolated private static let space = "pad.wiki"

    var body: some View {
        GeometryReader { proxy in
            // The shell fades the last of the page, which would eat the panes' own edges.
            let size = CGSize(width: proxy.size.width, height: max(0, proxy.size.height - ShellChrome.fadeHeight))
            if size.width < SettingsPadLayout.narrowest {
                PhoneWikiScreen(skills: skills, topic: $topic, showsWorldTopics: showsWorldTopics,
                                showsMixing: showsMixing, showsOutfits: showsOutfits)
            } else if size.width >= PadPanes.threePanes || size.width > size.height {
                beside(size)
            } else {
                below(size)
            }
        }
        .background { shortcuts }
    }

    private func beside(_ size: CGSize) -> some View {
        let topicWidth: CGFloat = size.width >= 1_150 ? 330 : size.width >= 1_000 ? 310 : 290
        let isLow = size.height < 700
        return HStack(alignment: .top, spacing: PadPanes.gap) {
            VStack(alignment: .leading, spacing: isLow ? 8 : 12) {
                title(iconSize: isLow ? 44 : 64)
                ForEach(topics) { topic in
                    Button { self.topic = topic } label: {
                        HStack(spacing: 16) {
                            icon(topic, size: isLow ? 52 : 72)
                            VStack(alignment: .leading, spacing: 2) {
                                name(topic, size: 22)
                                PadSettingsWords(topic.subtitle, size: PadPanes.Size.small, colour: IronroadStyle.muted)
                            }
                            Spacer(minLength: 0)
                        }
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, 18)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .topicStone(isChosen: topic == shown)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padHover()
                    .padChosen(topic == shown, joins: .trailing)
                    .onGeometryChange(for: CGFloat?.self) { [shown] in
                        topic == shown ? $0.frame(in: .named(Self.space)).maxY : nil
                    } action: { foot in
                        if let foot { chosenFoot = foot }
                    }
                    .zIndex(topic == shown ? 1 : 0)
                    .accessibilityIdentifier("phone.wiki.topic.\(topic.rawValue)")
                }
            }
            .frame(width: topicWidth, height: size.height)
            .containerIdentifier("phone.wiki.index")
            .zIndex(1)
            article(width: size.width - topicWidth - PadPanes.gap, least: min(size.height, chosenFoot + 14), most: size.height)
        }
        .coordinateSpace(.named(Self.space))
    }

    private func below(_ size: CGSize) -> some View {
        let gap: CGFloat = 18
        return PadWikiTopicsOverArticle(gap: gap) {
            VStack(alignment: .leading, spacing: 12) {
                title(iconSize: 64)
                HStack(spacing: 10) {
                    ForEach(topics) { topic in
                        Button { self.topic = topic } label: {
                            VStack(spacing: 8) {
                                icon(topic, size: 56)
                                name(topic, size: PadPanes.Size.button)
                                PadSettingsWords(topic.subtitle, size: PadPanes.Size.caption, colour: IronroadStyle.muted)
                            }
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 8).padding(.vertical, 14)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                            .topicStone(isChosen: topic == shown)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padHover()
                        .padChosen(topic == shown, joins: .bottom, gap: gap)
                        .accessibilityIdentifier("phone.wiki.topic.\(topic.rawValue)")
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .containerIdentifier("phone.wiki.index")
        } article: { height in
            article(width: size.width, least: 0, most: height)
        }
        .frame(height: size.height)
    }

    private func article(width: CGFloat, least: CGFloat, most: CGFloat) -> some View {
        PadWikiArticle(topic: shown, skills: skills, showsMixing: showsMixing, showsOutfits: showsOutfits,
                       width: width, least: least, most: most)
            .containerIdentifier("phone.wiki.article.\(shown.rawValue)")
            // Each article starts at its own top, not where the last was scrolled to.
            .id(shown)
    }

    private func title(iconSize: CGFloat) -> some View {
        HStack(spacing: 14) {
            PhoneWikiIcon().frame(width: iconSize * 49 / 43 * 0.8, height: iconSize * 0.8)
            PadSettingsWords(WikiArticle.guideTitle, size: 24, colour: PadWikiArticle.headingColour)
        }
        .frame(height: iconSize)
    }

    private func icon(_ topic: PhoneWikiTopic, size: CGFloat) -> some View {
        Image(topic.icon).resizable().interpolation(.none).scaledToFit().frame(width: size, height: size)
    }

    private func name(_ topic: PhoneWikiTopic, size: CGFloat) -> some View {
        PadSettingsWords(topic.title, size: size, colour: topic == shown ? IronroadStyle.figure : IronroadStyle.cream,
                         leading: 4)
    }

    private var shortcuts: some View {
        ZStack {
            Button("") { move(-1) }.keyboardShortcut(.upArrow, modifiers: [])
            Button("") { move(1) }.keyboardShortcut(.downArrow, modifiers: [])
        }
        .opacity(0)
        .disabled(!isActive)
    }

    private func move(_ steps: Int) {
        guard let index = topics.firstIndex(of: shown), topics.indices.contains(index + steps) else { return }
        topic = topics[index + steps]
    }
}

private extension View {
    func topicStone(isChosen: Bool) -> some View {
        stoneSurface(isChosen ? Color(red: 0.14, green: 0.16, blue: 0.12) : IronroadStyle.phoneRail.opacity(0.93),
                     border: IronroadStyle.phoneBevelDark, cornerRadius: 7, seed: 4_140)
    }
}

/// The topics take the height their words need, and the article the rest.
private struct PadWikiTopicsOverArticle<Topics: View, Article: View>: View {
    let gap: CGFloat
    @ViewBuilder let topics: () -> Topics
    @ViewBuilder let article: (CGFloat) -> Article

    var body: some View {
        VStack(spacing: gap) {
            topics().zIndex(1)
            GeometryReader { proxy in article(proxy.size.height) }
        }
    }
}
