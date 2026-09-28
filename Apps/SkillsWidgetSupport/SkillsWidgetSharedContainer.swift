import Foundation

extension SkillsWidgetStore {
    static func shared() -> Self? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: SkillsWidgetContract.appGroup)
            .map { Self(directory: $0.appendingPathComponent("SkillsWidget", isDirectory: true)) }
    }
}
