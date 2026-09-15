import SwiftUI

/// The consulted chart is a read-only view of the journey, not a travel action.
struct PhoneParchmentMapScreen: View {
    let region: WorldMapRegion
    let avatarLegIndex: Int
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var zoom: CGFloat = 1
    @State private var pan = CGSize.zero
    @State private var dragStart: CGSize?
    @State private var selectedNodeID: String?
    @GestureState private var magnification: CGFloat = 1

    private let ink = Color(red: 0.30, green: 0.21, blue: 0.12)
    private let paper = Color(red: 0.89, green: 0.80, blue: 0.63)
    private let seal = Color(red: 0.51, green: 0.23, blue: 0.16)
    private var chart: ParchmentMapProjection {
        ParchmentMapProjection(region: region, avatarLegIndex: avatarLegIndex)
    }
    private var inspectedNode: WorldMapNode? {
        chart.revealedNodes.first { $0.id == selectedNodeID } ?? chart.currentNode
    }
    private var effectiveZoom: CGFloat { min(2.5, max(1, zoom * magnification)) }

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { proxy in
                let size = proxy.size
                let scale = min(size.width / 900, size.height / 1200)
                ZStack {
                    Color(red: 0.73, green: 0.60, blue: 0.42).opacity(0.4)
                    Image("WorldMapParchment")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 900 * scale * effectiveZoom, height: 1200 * scale * effectiveZoom)
                        .opacity(reduceTransparency ? 1 : 0.91)
                        .position(x: size.width / 2 + pan.width, y: size.height / 2 + pan.height)
                        .accessibilityHidden(true)

                    Path { path in
                        for (index, node) in chart.revealedNodes.enumerated() {
                            let p = point(chart.position(for: node), in: size)
                            if index == 0 { path.move(to: p) } else { path.addLine(to: p) }
                        }
                    }
                    .stroke(ink.opacity(0.65), style: StrokeStyle(lineWidth: 1.5, dash: [3, 5]))
                    .accessibilityHidden(true)

                    terrainLabel("THE MOOR", at: MapPoint(x: 400, y: 392), in: size)
                    terrainLabel("WOODLAND", at: MapPoint(x: 212, y: 680), in: size)

                    ForEach(chart.revealedNodes) { node in
                        if node.kind == .waypoint, node.id != chart.currentNode?.id {
                            Circle().fill(paper).overlay(Circle().stroke(ink, lineWidth: 1))
                                .frame(width: 6, height: 6)
                                .position(point(chart.position(for: node), in: size))
                                .accessibilityHidden(true)
                        } else {
                            landmark(node)
                                .position(point(chart.position(for: node), in: size))
                        }
                    }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 6)
                    .onChanged { value in
                        if dragStart == nil { dragStart = pan }
                        let start = dragStart ?? .zero
                        pan = bounded(CGSize(width: start.width + value.translation.width,
                                             height: start.height + value.translation.height), in: size)
                    }
                    .onEnded { _ in dragStart = nil })
                .simultaneousGesture(MagnifyGesture()
                    .updating($magnification) { value, state, _ in state = value.magnification }
                    .onEnded { value in
                        zoom = min(2.5, max(1, zoom * value.magnification))
                        pan = bounded(pan, in: size)
                    })
                .overlay(alignment: .bottomTrailing) { controls(in: size).padding(8) }
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(IronroadStyle.muted.opacity(0.7)))
                .accessibilityElement(children: .contain)
                .accessibilityLabel("\(region.name) terrain")
                .accessibilityValue("\(Int(zoom * 100)) per cent")
                .accessibilityIdentifier("phone.route-map.chart")
                .onChange(of: size) { _, new in pan = bounded(pan, in: new) }
            }

            HStack(spacing: 10) {
                Image(systemName: "location.fill")
                    .foregroundStyle(paper)
                    .frame(width: 30, height: 30)
                    .background(seal, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(inspectedNode.map { chart.title(for: $0) } ?? region.name)
                        .font(IronroadStyle.gameFont(size: 19))
                        .foregroundStyle(IronroadStyle.figure)
                    Text(inspectedNode.map { chart.detail(for: $0) } ?? "Position unavailable")
                        .font(.system(size: 11))
                        .foregroundStyle(IronroadStyle.cream)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 40)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("phone.route-map.location")
            Text("Tap Map again to fold away")
                .font(IronroadStyle.gameFont(size: 16))
                .foregroundStyle(IronroadStyle.figure)
                .frame(maxWidth: .infinity, minHeight: 26)
                .overlay(alignment: .top) { Rectangle().fill(IronroadStyle.muted.opacity(0.45)).frame(height: 1) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.route-map.screen")
        .onChange(of: avatarLegIndex) { _, _ in selectedNodeID = nil }
    }

    private func point(_ point: MapPoint, in size: CGSize) -> CGPoint {
        let scale = min(size.width / 900, size.height / 1200) * effectiveZoom
        return CGPoint(x: size.width / 2 + (point.x - 450) * scale + pan.width,
                       y: size.height / 2 + (point.y - 600) * scale + pan.height)
    }

    private func bounded(_ candidate: CGSize, in size: CGSize) -> CGSize {
        let scale = min(size.width / 900, size.height / 1200) * zoom
        let x = max(0, (900 * scale - size.width) / 2)
        let y = max(0, (1200 * scale - size.height) / 2)
        return CGSize(width: min(x, max(-x, candidate.width)), height: min(y, max(-y, candidate.height)))
    }

    private func terrainLabel(_ text: String, at location: MapPoint, in size: CGSize) -> some View {
        Text(text).font(.system(size: 10, weight: .semibold, design: .serif))
            .foregroundStyle(ink).padding(2).background(paper.opacity(0.6), in: Capsule())
            .position(point(location, in: size))
            .allowsHitTesting(false).accessibilityHidden(true)
    }

    private func landmark(_ node: WorldMapNode) -> some View {
        let isPlayer = node.id == chart.currentNode?.id
        let selected = node.id == inspectedNode?.id
        return Button { selectedNodeID = node.id } label: {
            ZStack {
                Circle().fill(isPlayer ? seal : paper)
                    .overlay(Circle().stroke(selected ? (isPlayer ? paper : seal) : ink, lineWidth: selected ? 2.5 : 1.5))
                    .frame(width: 27, height: 27)
                Image(systemName: isPlayer ? "location.north.fill" : symbol(for: node.kind))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(isPlayer ? paper : ink)
                if isPlayer {
                    Text("YOU ARE HERE").font(.system(size: 9, weight: .bold, design: .serif))
                        .foregroundStyle(ink).padding(2).background(paper.opacity(0.9), in: Capsule())
                        .fixedSize().offset(y: -24)
                } else if node.kind != .waypoint {
                    Text(chart.title(for: node)).font(.system(size: 10, weight: .semibold, design: .serif))
                        .foregroundStyle(ink).padding(2).background(paper.opacity(0.8), in: Capsule())
                        .fixedSize().offset(x: node.kind == .campfire ? -56 : 55)
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(chart.title(for: node)). \(chart.detail(for: node))")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("phone.route-map.node.\(node.id)")
    }

    private func controls(in size: CGSize) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                chartButton("−", label: "Zoom out", id: "zoom-out", disabled: zoom <= 1) {
                    zoom = max(1, zoom - 0.5); pan = bounded(pan, in: size)
                }
                chartButton("+", label: "Zoom in", id: "zoom-in", disabled: zoom >= 2.5) {
                    zoom = min(2.5, zoom + 0.5); pan = bounded(pan, in: size)
                }
            }
            HStack(spacing: 4) {
                chartButton("Fit", label: "Fit the whole region", id: "fit", disabled: zoom == 1) {
                    zoom = 1; pan = .zero
                }
                chartButton("You", label: "Find your position", id: "locate", disabled: chart.currentNode == nil) {
                    guard let node = chart.currentNode else { return }
                    selectedNodeID = node.id; zoom = 2
                    let p = chart.position(for: node), scale = min(size.width / 900, size.height / 1200) * zoom
                    pan = bounded(CGSize(width: (450 - p.x) * scale, height: (600 - p.y) * scale), in: size)
                }
            }
        }
    }

    private func chartButton(_ title: String, label: String, id: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(title == "−" || title == "+" ? .system(size: 22) : IronroadStyle.gameFont(size: 18))
                .foregroundStyle(ink.opacity(disabled ? 0.5 : 1))
                .frame(width: 44, height: 44)
                .background(paper.opacity(0.95), in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(ink.opacity(0.5)))
        }
        .buttonStyle(ParchmentChartButtonStyle()).disabled(disabled)
        .accessibilityLabel(label).accessibilityIdentifier("phone.route-map.\(id)")
    }

    private func symbol(for kind: WorldMapNode.Kind) -> String {
        switch kind {
        case .waypoint: "circle"
        case .campfire: "flame"
        case .merchant: "cart"
        case .treasure: "shippingbox"
        case .event: "sparkle"
        case .boss: "crown"
        case .den: "pawprint"
        case .gather: "leaf"
        }
    }
}

private struct ParchmentChartButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.brightness(configuration.isPressed ? -0.06 : 0)
    }
}
