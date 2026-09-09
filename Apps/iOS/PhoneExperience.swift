import Combine
import Foundation
import SwiftUI

enum PhoneExperience: String, CaseIterable, Identifiable {
    case workouts
    case journey
    var id: String { rawValue }
    var title: String { self == .workouts ? "Workouts" : "Journey" }

    static func launchOverride(arguments: [String]) -> Self? {
        if arguments.contains("--ironroad-workouts") { return .workouts }
        if arguments.contains("--ironroad-journey")
            || arguments.contains(where: { $0.hasPrefix("--ironroad-demo-") }) {
            return .journey
        }
        return nil
    }
}

@MainActor
final class PhoneExperiencePreference: ObservableObject {
    static let defaultsKey = "ironroad.phone.experience"
    @Published private(set) var selection: PhoneExperience
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, initialOverride: PhoneExperience? = nil) {
        self.defaults = defaults
        selection = initialOverride
            ?? defaults.string(forKey: Self.defaultsKey).flatMap(PhoneExperience.init(rawValue:))
            ?? .workouts
    }

    func select(_ value: PhoneExperience) {
        defaults.set(value.rawValue, forKey: Self.defaultsKey)
        selection = value
    }
}

/// Factories stay lazy: evaluating the workout branch cannot construct Journey
/// services. The production Journey factory owns its Energy/game composition.
struct PhoneExperienceRoot<Workouts: View, Journey: View>: View {
    @ObservedObject var preference: PhoneExperiencePreference
    let workouts: () -> Workouts
    let journey: () -> Journey

    var body: some View {
        switch preference.selection {
        case .workouts: workouts()
        case .journey: journey()
        }
    }
}

struct PhoneExperienceSettingsSection: View {
    @ObservedObject var preference: PhoneExperiencePreference

    var body: some View {
        Section("Experience") {
            Picker("Experience", selection: Binding(
                get: { preference.selection }, set: { preference.select($0) }
            )) {
                ForEach(PhoneExperience.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("phone.settings.experience")
            Text("Your workout progress is shared by both experiences.")
                .font(.footnote)
                .foregroundStyle(IronroadStyle.muted)
        }
        .listRowBackground(IronroadStyle.well)
    }
}
