import IronroadCore
import SwiftUI

/// One preparation task for the shell. This object also lets ConnectionSettings
/// close the cache before it clears a player's other files.
@MainActor
final class WardrobeSession {
    struct Resources: Sendable {
        let local: URL
        let origin: URL
    }

    nonisolated static let bundledResources: Resources? = {
        guard let local = Bundle.main.resourceURL,
              Bundle.main.url(forResource: "wardrobe", withExtension: "json") != nil,
              let origin = Bundle.main.url(forResource: "wardrobe-origin", withExtension: "txt") else { return nil }
        return Resources(local: local, origin: origin)
    }()

    private struct Player: Sendable {
        let scope: String
        let cache: WardrobeCache
        let fetch: WardrobeCache.Fetch
        let poses: [String]
    }

    private let root: URL
    private let resources: Resources?
    private var current: Player?
    private var request: (scope: String, id: UUID, seated: Set<String>)?

    init(root: URL, resources: Resources? = WardrobeSession.bundledResources) {
        self.root = root
        self.resources = resources
    }

    var isEnabled: Bool { resources != nil }

    func leave(except scope: String? = nil) {
        if let request, request.scope != scope { self.request = nil }
        if let current, current.scope != scope {
            current.cache.stopWrites()
            self.current = nil
            Task { await current.cache.retire() }
        }
    }

    func retire(_ scope: String) {
        if request?.scope == scope || current?.scope == scope { leave() }
    }

    func prepare(scope: String, body: OwnBody, show: @escaping @MainActor @Sendable (WardrobeReady) -> Void) async {
        guard let resources, !Task.isCancelled else { return }
        leave(except: scope)
        let id = UUID()
        request = (scope, id, [])
        defer { if request?.id == id { request = nil } }

        if current == nil {
            let root = self.root
            let opening = Task.detached(priority: .utility) { () throws -> Player in
                let address = try String(contentsOf: resources.origin, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
                guard let base = URL(string: address) else { throw URLError(.badURL) }
                let transport = try WardrobeCache.Transport(base: base)
                let cache = try WardrobeCache(local: resources.local, player: scope, root: root)
                let poses = cache.availablePoses
                let seated = ["RestRoadTallSitting", "RestRoadWideSitting"].filter(poses.contains)
                return Player(scope: scope, cache: cache, fetch: transport.fetch, poses: seated + poses.subtracting(seated).sorted())
            }
            let opened = try? await opening.value
            guard !Task.isCancelled, request?.id == id else { return }
            current = opened
        }
        guard let player = current, !player.poses.isEmpty else { return }

        let seated: WardrobeCache.PoseReady = { [weak self] pose in
            guard pose.hasSuffix("Sitting") else { return }
            await self?.showSeated(pose, player: player, body: body, id: id, show: show)
        }
        // Put the saved outfit first and allow each seated pose to appear as
        // soon as its own layers are verified. The disk pin still needs every pose.
        do {
            try await player.cache.prepare(player.poses, of: body, poseReady: seated, fetch: nil)
        } catch {
            guard !Task.isCancelled, request?.id == id else { return }
            try? await player.cache.prepare(player.poses, of: body, poseReady: seated, fetch: player.fetch)
        }
        guard !Task.isCancelled, request?.id == id else { return }
        show(WardrobeReady(scope: scope, body: body, cache: player.cache, id: id, poses: Set(player.poses)))
    }

    private func showSeated(_ pose: String, player: Player, body: OwnBody, id: UUID,
                            show: @MainActor @Sendable (WardrobeReady) -> Void) {
        guard !Task.isCancelled, var request, request.id == id, request.seated.insert(pose).inserted else { return }
        self.request = request
        show(WardrobeReady(scope: player.scope, body: body, cache: player.cache, id: id, poses: request.seated))
    }
}

/// Changes whenever a preparation could have made more poses available.
struct WardrobeReady: Equatable, Sendable {
    let scope: String
    let body: OwnBody
    let cache: WardrobeCache
    var id = UUID()
    var poses: Set<String>? = nil

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id && lhs.poses == rhs.poses }
    func includes(_ pose: String) -> Bool { poses?.contains(pose) ?? true }

    func matches(scope: String?, body: OwnBody?) -> Bool { self.scope == scope && self.body == body }

    func figure(_ name: String, using art: OwnBodyArt) async -> FigureArt? {
        guard includes(name), !Task.isCancelled, let layers = try? await cache.layers(name, of: body), !Task.isCancelled else { return nil }
        return await Task.detached(priority: .utility) { art.figure(name, of: body, layers: layers) }.value
    }
}

private struct WardrobeHost: ViewModifier {
    let settings: ConnectionSettings
    let body: OwnBody?
    let bodyScope: String?
    @Environment(\.scenePhase) private var phase
    @State private var ready: WardrobeReady?

    private struct Subject: Equatable {
        let scope: String?
        let body: OwnBody?
        let active: Bool
        let version: Int
    }

    func body(content: Content) -> some View {
        let session = settings.wardrobe
        let scope = settings.wardrobeScope
        let wearer = !session.isEnabled || (scope != nil && bodyScope == scope) ? body : nil
        let subject = Subject(scope: scope, body: wearer, active: phase == .active, version: settings.configurationVersion)
        content
            .environment(\.ownBody, wearer)
            .environment(\.wardrobeReady, ready.flatMap { $0.matches(scope: scope, body: wearer) ? $0 : nil })
            .environment(\.wardrobeScope, session.isEnabled ? scope : nil)
            .onChange(of: scope) { _, scope in
                if ready?.scope != scope { ready = nil }
            }
            .task(id: subject) {
                guard session.isEnabled, subject.active, let scope = subject.scope, let body = subject.body,
                      settings.wardrobeScope == scope, settings.configurationVersion == subject.version else { return }
                await session.prepare(scope: scope, body: body) {
                    if settings.wardrobeScope == scope && settings.configurationVersion == subject.version { ready = $0 }
                }
            }
    }
}

extension View {
    func wardrobe(for settings: ConnectionSettings, body: OwnBody?, bodyScope: String?) -> some View {
        modifier(WardrobeHost(settings: settings, body: body, bodyScope: bodyScope))
    }
}

extension EnvironmentValues {
    @Entry var wardrobeReady: WardrobeReady?
    @Entry var wardrobeScope: String?
}

/// A lightweight loader for the views that draw a pose directly.
struct WardrobeFigures<Content: View>: View {
    let poses: [String]
    @ViewBuilder let content: ([String: FigureArt]) -> Content
    @Environment(\.wardrobeReady) private var ready
    @State private var loaded: (wardrobe: WardrobeReady, art: [String: FigureArt])?

    private struct Subject: Equatable {
        let wardrobe: UUID?
        let poses: [String]
    }

    var body: some View {
        let available = poses.filter { ready?.includes($0) == true }
        let subject = Subject(wardrobe: available.isEmpty ? nil : ready?.id, poses: available)
        let art: [String: FigureArt] = if let loaded, let ready, loaded.wardrobe.matches(scope: ready.scope, body: ready.body),
                                         poses.allSatisfy({ loaded.art[$0] != nil }) {
            loaded.art
        } else { [:] }
        content(art)
            .task(id: subject) {
                guard let ready, !subject.poses.isEmpty else {
                    if ready == nil { loaded = nil }
                    return
                }
                var art = [String: FigureArt]()
                for pose in subject.poses {
                    if let figure = await ready.figure(pose, using: .shipped) { art[pose] = figure }
                    guard !Task.isCancelled else { return }
                }
                if !poses.isEmpty, art.count == poses.count { loaded = (ready, art) }
            }
    }
}
