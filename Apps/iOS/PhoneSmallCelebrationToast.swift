import IronroadCore
import SwiftUI
import UIKit

struct PhoneSmallCelebrationToast: View {
    let notice: SmallCelebrationNotice
    @Environment(\.shellLayout) private var layout
    private var isPad: Bool { layout.style == .pad }

    var body: some View {
        HStack(spacing: 9) {
            Group {
                switch notice.icon {
                case .skill(let skill): SkillIcon(skill: skill)
                case .asset(let name): Image(name).resizable().interpolation(.none).scaledToFit()
                }
            }
            .frame(width: 29, height: 29)
            IronroadStyle.wordsText(notice.text, size: PhoneWorkoutXPToastLayout.wordSize(in: layout.style))
                .font(IronroadStyle.gameFont(size: PhoneWorkoutXPToastLayout.wordSize(in: layout.style)))
                .foregroundStyle(IronroadStyle.figure)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, isPad ? 20 : 14).padding(.vertical, 7)
        .frame(minHeight: isPad ? 45 : nil)
        // As wide as its words on iPad, where the page is far wider than any of them.
        .frame(maxWidth: isPad ? nil : .infinity)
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


/// Measure the unchanged toast's complete text using its registered house face.
/// The proposed width is the whole toast, including padding, icon and spacing.
@MainActor
enum PhoneWorkoutXPToastLayout {
    static func wordSize(in style: ShellLayout.Style) -> CGFloat { style == .pad ? 19 : 17 }

    static func fits(text: String, availableWidth: CGFloat, style: ShellLayout.Style = .phone) -> Bool {
        let textWidth = availableWidth - (style == .pad ? 40 : 28) - 29 - 9
        guard availableWidth.isFinite, textWidth.isFinite, textWidth > 0, !text.isEmpty,
              let name = IronroadStyle.runeScapeFontName,
              let font = UIFont(name: name, size: wordSize(in: style)), font.fontName == name else { return false }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        let storage = NSTextStorage(attributedString: NSAttributedString(string: text,
            attributes: [.font: font, .paragraphStyle: paragraph]))
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: textWidth, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.maximumNumberOfLines = 0
        container.lineBreakMode = .byWordWrapping
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        let glyphs = layout.glyphRange(for: container)
        let characters = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        guard glyphs.location == 0, glyphs.length > 0, glyphs.length == layout.numberOfGlyphs,
              characters == NSRange(location: 0, length: (text as NSString).length) else { return false }
        var lines = 0
        var complete = true
        layout.enumerateLineFragments(forGlyphRange: glyphs) { _, used, _, range, stop in
            lines += 1
            let bounds = layout.boundingRect(forGlyphRange: range, in: container)
            let truncated = layout.truncatedGlyphRange(inLineFragmentForGlyphAt: range.location)
            if lines > 2 || truncated.location != NSNotFound
                || !used.minX.isFinite || !used.maxX.isFinite
                || !bounds.minX.isFinite || !bounds.maxX.isFinite
                || used.minX < -0.01 || used.maxX > textWidth + 0.01
                || bounds.minX < -0.01 || bounds.maxX > textWidth + 0.01 {
                complete = false
                stop.pointee = true
            }
        }
        if layout.extraLineFragmentTextContainer === container { lines += 1 }
        return complete && (1...2).contains(lines)
    }
}

/// The existing inbox selects and owns delivery; this only chooses its rendering.
struct PhoneWorkoutOutcomeBanner: View {
    @ObservedObject var inbox: PhoneOutcomeInbox
    let inFight: Bool
    /// Below the iPhone's top bar of tabs, which the small one must not cover.
    var smallTopInset = PhoneShellOverlayLayout.topRailHeight
    @Environment(\.celebrationFeedback) private var feedback
    @Environment(\.shellLayout) private var layout
    @State private var smallLifetime: SmallLifetime?

    /// How long the small one stays. The test that presses it asks for longer: on
    /// a busy Mac two seconds can be over before the press has been sent.
    private static var stay: TimeInterval {
        #if DEBUG
        if let review = ProcessInfo.processInfo.environment["IRONROAD_XP_TOAST_REVIEW_SECONDS"].flatMap(Double.init) {
            return review
        }
        #endif
        return 2
    }

    private var isPad: Bool { layout.style == .pad }

    private struct SmallLifetime: Equatable {
        let render: PhoneOutcomeRenderTaskIdentity
        let deadline: Date
    }

    var body: some View {
        GeometryReader { geometry in
            if let content = inbox.banner {
                let identity = inbox.presentationIdentity
                if !inFight, let notice = inbox.smallXPNotice(for: content, identity: identity),
                   PhoneWorkoutXPToastLayout.fits(text: notice.text, availableWidth: isPad
                       ? min(geometry.size.width, layout.notice.width) : geometry.size.width - 34, style: layout.style) {
                    smallBanner(content: content, notice: notice, identity: identity)
                        .shellNoticePlace(layout, isToast: true)
                        .padding(.horizontal, isPad ? 0 : 17)
                        .padding(.top, smallTopInset)
                } else {
                    PhoneOutcomeBanner(content: content, renderIdentity: identity,
                        open: { inbox.selectBanner() },
                        dismiss: { inbox.dismissBanner(eventID: content.id) },
                        didRenderCanonical: { await inbox.didRenderCanonical($0) },
                        celebratesPets: { inbox.celebratesPets(of: content.id) })
                        .shellNoticePlace(layout, isToast: false)
                }
            }
        }
        .task(id: smallLifetime) {
            guard let lifetime = smallLifetime else { return }
            let delay = lifetime.deadline.timeIntervalSinceNow
            if delay > 0 {
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            }
            guard !Task.isCancelled, smallLifetime == lifetime else { return }
            inbox.expireSmallXP(eventID: lifetime.render.eventID, identity: lifetime.render.presentation)
        }
    }

    private func smallBanner(content: PhoneOutcomeBannerContent, notice: SmallCelebrationNotice,
                             identity: PhoneOutcomePresentationIdentity) -> some View {
        let render = PhoneOutcomeRenderTaskIdentity(eventID: content.id, presentation: identity,
            isCanonical: true, canonicalContent: content.item)
        return Button { inbox.selectBanner() } label: {
            PhoneSmallCelebrationToast(notice: notice)
                // An independent hit surface surrounds the decoration-only toast.
                .background(Color.clear.contentShape(Rectangle()))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("phone.outcome.banner.open")
        .task(id: render) {
            await Task.yield()
            guard !Task.isCancelled,
                  inbox.smallXPNotice(for: content, identity: identity) == notice,
                  inbox.beginSmallXPRender(eventID: content.id, identity: identity),
                  inbox.smallXPNotice(for: content, identity: identity) == notice else { return }
            // The deadline belongs to the mounted presentation, not the POST's
            // latency or a seen-cache update. The parent keeps it across re-layout.
            smallLifetime = .init(render: render, deadline: Date().addingTimeInterval(Self.stay))
            feedback.celebrate(.small)
            if let item = content.item {
                await inbox.didRenderCanonical(.init(item: item, identity: identity))
            }
        }
    }
}
