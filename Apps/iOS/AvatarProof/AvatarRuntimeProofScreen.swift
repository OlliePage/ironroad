#if DEBUG
import SwiftUI

struct AvatarRuntimeProofScreen: View {
    @StateObject private var renderer = AvatarProofRenderer()
    @State private var configuration = AvatarProofConfiguration()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = false

    private var stillPresentation: Bool {
        reduceMotion || ProcessInfo.processInfo.arguments.contains("--ironroad-avatar-proof-reduce-motion")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Avatar lab").font(.title2.bold())
                    Text("Technical mesh · not final art").foregroundStyle(.secondary)
                    Text("Local samples only. Your XP, Move Points and kit are untouched.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Picker("Camera treatment", selection: $configuration.treatment) {
                    ForEach(AvatarProofConfiguration.Treatment.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("avatar.proof.treatment")
                AvatarProofViewport(
                    renderer: renderer, configuration: configuration,
                    active: visible && scenePhase == .active, reduceMotion: stillPresentation
                )
                .frame(height: 340)
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .accessibilityIdentifier("avatar.proof.viewport")
                HStack {
                    Text(renderer.status)
                        .font(.caption.monospaced()).foregroundStyle(renderer.failed ? .red : .secondary)
                        .accessibilityIdentifier(renderer.ready && !renderer.failed ? "avatar.proof.ready" : "avatar.proof.status")
                    Spacer()
                    Button("Check") { Task { await renderer.verifyLiveState() } }
                        .frame(minWidth: 44, minHeight: 44).disabled(!renderer.ready || renderer.checking)
                        .accessibilityIdentifier("avatar.proof.check")
                }
                if !renderer.verification.isEmpty {
                    Text(renderer.verification).font(.caption.monospaced())
                        .accessibilityIdentifier("avatar.proof.verification")
                }
                HStack {
                    Picker("Motion", selection: $configuration.motion) {
                        ForEach(AvatarProofConfiguration.Motion.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("avatar.proof.motion")
                    Button(configuration.paused ? "Play" : "Pause") { configuration.paused.toggle() }
                        .frame(minWidth: 52, minHeight: 44)
                        .accessibilityIdentifier("avatar.proof.pause")
                    Button { configuration.turned.toggle() } label: { Image(systemName: "arrow.triangle.2.circlepath") }
                        .frame(minWidth: 44, minHeight: 44).accessibilityLabel("Turn camera around")
                }
                if stillPresentation { Text("Reduce Motion: still pose; idle and walk are paused.").font(.caption) }
                HStack {
                    ForEach(AvatarProofConfiguration.Preset.allCases, id: \.self) { preset in
                        Button(preset.rawValue) { configuration.apply(preset) }
                            .font(.caption).frame(maxWidth: .infinity, minHeight: 44)
                            .buttonStyle(.bordered).accessibilityIdentifier("avatar.proof.\(preset.rawValue.lowercased())")
                    }
                }
                growthSlider("Upper body", value: $configuration.upper, id: "upper")
                growthSlider("Lower body", value: $configuration.lower, id: "lower")
                growthSlider("Definition", value: $configuration.lean, id: "lean")
                Toggle("Iron cuirass (sample)", isOn: $configuration.armour).accessibilityIdentifier("avatar.proof.armour")
                Toggle("Ash spear (sample)", isOn: $configuration.weapon).accessibilityIdentifier("avatar.proof.weapon")
                Text("Same appearance: \(configuration.appearanceKey.prefix(12))")
                    .font(.caption.monospaced()).accessibilityIdentifier("avatar.proof.appearance-key")
                Text("Fixed height · five growth shapes · in-place walk\nMap: perspective + material lighting\nFight: orthographic + four-tone shading\nNo combat, route spending or production-art approval is implied.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Reset lab") { configuration = AvatarProofConfiguration() }
                    .frame(minHeight: 44).accessibilityIdentifier("avatar.proof.reset")
            }
            .padding(18)
        }
        .background(Color(red: 0.055, green: 0.065, blue: 0.07))
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .navigationTitle("Avatar lab")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("avatar.proof.screen")
        .onAppear { visible = true }
        .onDisappear {
            visible = false
            renderer.update(configuration, active: false, reduceMotion: stillPresentation)
        }
    }

    private func growthSlider(_ title: String, value: Binding<Double>, id: String) -> some View {
        VStack(spacing: 3) {
            HStack { Text(title); Spacer(); Text("\(AvatarProofConfiguration.displayed(value.wrappedValue) / 10)%").monospacedDigit() }
                .font(.caption)
            Slider(value: value, in: 0...1, step: 0.025) { Text(title) }
                .accessibilityIdentifier("avatar.proof.\(id)")
        }
    }
}
#endif
