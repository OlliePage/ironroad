import IronroadCore
import SwiftUI

/// Fetches the region the traveller is in, and shows its road once it is there.
/// Another region is another road, laid out from nothing.
@available(iOS 27.0, *)
struct VistaDoor<Road: View>: View {
    /// What the server keeps the region by; nil until it has said.
    let document: JourneyRegionDocumentKey?
    let read: @MainActor (JourneyRegionDocumentKey) async throws -> WorldRegion
    /// Asks the server where the traveller is, which may change `document`.
    let askAgain: @MainActor () async -> Void
    @ViewBuilder let road: (WorldRegion) -> Road

    private struct Found {
        let document: JourneyRegionDocumentKey
        let region: WorldRegion
    }

    private struct Attempt: Equatable {
        let document: JourneyRegionDocumentKey?
        let number: Int
    }

    @State private var found: Found?
    @State private var hasFailed = false
    @State private var attempts = 0

    var body: some View {
        ZStack {
            Color.black
            if let found, found.document == document {
                road(found.region).id(found.document)
            } else if hasFailed {
                VStack(spacing: 12) {
                    IronroadStyle.wordsText(JourneyWalkCopy.roadNotRead, size: 16)
                        .foregroundStyle(IronroadStyle.cream)
                        .multilineTextAlignment(.center)
                    Button { attempts += 1 } label: {
                        IronroadStyle.wordsText(JourneyWalkCopy.tryAgain, size: 18)
                            .foregroundStyle(IronroadStyle.levelUp)
                            .frame(minWidth: 120, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("phone.vista.retry")
                }
                .padding(24)
            } else {
                ProgressView().tint(IronroadStyle.cream)
            }
        }
        .task(id: Attempt(document: document, number: attempts)) { await open() }
    }

    private func open() async {
        guard found == nil || found?.document != document else { return }
        hasFailed = false
        // Asked for again, it may no longer be the region the traveller is in.
        if document == nil || attempts > 0 { await askAgain() }
        guard !Task.isCancelled else { return }
        do {
            guard let document else { throw RegionDocumentFiles.Fault.anotherRegion }
            let region = try await read(document)
            guard !Task.isCancelled else { return }
            found = Found(document: document, region: region)
        } catch {
            hasFailed = !Task.isCancelled
        }
    }
}
