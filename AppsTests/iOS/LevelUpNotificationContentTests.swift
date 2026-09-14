import SwiftUI
import UIKit
import UserNotifications
import XCTest
@testable import Ironroad

@MainActor
final class LevelUpNotificationContentTests: XCTestCase {
    func testExpandedContentUsesPaperAndExactStoredText() async throws {
        let content = notificationPreviewContent()
        let controller = LevelUpNotificationContentController()
        controller.display(content)
        let host = try WorkoutViewHost(NotificationControllerHost(controller: controller)
            .frame(height: 300).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(IronroadStyle.background))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertGreaterThan(try notificationPaperFraction(in: host.window), 0.06)
        let text = try host.renderedText(test: self, name: "expanded-notification-stored-level-up")
        // Vision reads this bitmap font's exclamation mark as a full stop;
        // the exact stored punctuation is pinned on the real preview below.
        XCTAssertTrue(text.contains("congratulations"), text)
        XCTAssertTrue(text.contains("chest") && text.contains("30"), text)
        XCTAssertFalse(text.contains("triceps") || text.contains("359") || text.contains("levels gained"), text)
        XCTAssertEqual(controller.preview?.title, content.title)
        XCTAssertEqual(controller.preview?.body, content.body)
        XCTAssertEqual(controller.preview?.finalLevel, 30)
        XCTAssertEqual(controller.preview?.notificationID, phoneEventID(301) + ".level.chest")
        XCTAssertFalse(text.contains("stats at this update") || text.contains("tap here to continue"), text)
    }

    func testInvalidReplacementClearsPriorSkillArtAndKeepsPlainText() async throws {
        let controller = LevelUpNotificationContentController()
        controller.display(notificationPreviewContent())
        let host = try WorkoutViewHost(NotificationControllerHost(controller: controller)
            .frame(height: 300).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(IronroadStyle.background))
        host.window.overrideUserInterfaceStyle = .dark
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(200))
        let invalid = notificationPreviewContent(iconToken: "skill.unknown")
        invalid.title = "Stored replacement alert"
        invalid.body = "Open Ironroad to read the result."
        controller.display(invalid)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertNil(controller.preview)
        XCTAssertLessThan(try notificationPaperFraction(in: host.window), 0.02)
        let text = try host.renderedText(test: self, name: "expanded-notification-invalid-art-fallback")
        XCTAssertTrue(text.contains(invalid.title.lowercased()), text)
        XCTAssertTrue(text.contains(invalid.body.lowercased()), text)
        XCTAssertFalse(text.contains("your chest level"), text)
    }

    func testLargerTextReflowsOneFinalSkillLevelAndUpdatesPreferredHeight() async throws {
        let content = notificationPreviewContent(iconToken: "skill.flexibility", finalLevel: 99)
        let controller = LevelUpNotificationContentController()
        controller.display(content)
        let host = try WorkoutViewHost(NotificationControllerHost(controller: controller)
            .frame(width: 340, height: 690).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(IronroadStyle.background))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(200))
        let normalHeight = controller.preferredContentSize.height
        controller.traitOverrides.preferredContentSizeCategory = .accessibilityExtraLarge
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertGreaterThan(controller.preferredContentSize.height, normalHeight)
        XCTAssertEqual(controller.preferredContentSize.width, 340, accuracy: 1)
        let text = try host.renderedText(test: self, name: "expanded-notification-larger-text-flexibility-99")
        XCTAssertTrue(text.contains("congratulations"), "The headline must not split inside its word: \(text)")
        XCTAssertTrue(text.contains("flexibility") && text.contains("99"), text)
        XCTAssertFalse(text.contains("chest") || text.contains("triceps") || text.contains("xp"), text)
        XCTAssertEqual(controller.preview?.body, content.body)
    }

    func testFitnessNoticeRendersTheWeaponArtInTheExpandedView() async throws {
        let content = notificationPreviewContent(iconToken: "fitness", finalLevel: 14)
        let controller = LevelUpNotificationContentController()
        controller.display(content)
        let host = try WorkoutViewHost(NotificationControllerHost(controller: controller)
            .frame(width: 340, height: 300).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(IronroadStyle.background))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(controller.preview?.subject, .fitness)
        XCTAssertEqual(controller.preview?.notificationID, phoneEventID(301) + ".level.fitness")
        XCTAssertEqual(controller.preview?.finalLevel, 14)
        let text = try host.renderedText(test: self, name: "expanded-notification-fitness-14")
        XCTAssertTrue(text.contains("congratulations"), text)
        XCTAssertTrue(text.contains("fitness") && text.contains("14"), text)
        XCTAssertFalse(text.contains("chest") || text.contains("xp"), text)
    }

    func testAnotherSkillFromSameWorkoutReplacesItsDistinctPreview() async throws {
        let controller = LevelUpNotificationContentController()
        controller.display(notificationPreviewContent())
        let host = try WorkoutViewHost(NotificationControllerHost(controller: controller)
            .frame(height: 300).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(IronroadStyle.background))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(150))
        controller.display(notificationPreviewContent(iconToken: "skill.triceps", finalLevel: 2))
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(controller.preview?.eventID, phoneEventID(301))
        XCTAssertEqual(controller.preview?.notificationID, phoneEventID(301) + ".level.triceps")
        XCTAssertEqual(controller.preview?.subject, .skill(.triceps))
        XCTAssertEqual(controller.preview?.finalLevel, 2)
        let text = try host.renderedText(test: self, name: "expanded-notification-triceps-2")
        XCTAssertTrue(text.contains("triceps") && text.contains("2"), text)
        XCTAssertFalse(text.contains("chest") || text.contains("30") || text.contains("xp"), text)
    }

    func testPlainFallbackRemainsReadableInALightInterface() async throws {
        let content = notificationPreviewContent(iconToken: "skill.unknown")
        content.title = "Stored replacement alert"
        content.body = "Open Ironroad to read the result."
        let controller = LevelUpNotificationContentController()
        controller.display(content)
        let host = try WorkoutViewHost(NotificationControllerHost(controller: controller)
            .frame(height: 300).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white))
        host.window.overrideUserInterfaceStyle = .light
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(200))
        let text = try host.renderedText(test: self, name: "expanded-notification-light-interface-fallback")
        XCTAssertTrue(text.contains(content.title.lowercased()), text)
        XCTAssertTrue(text.contains(content.body.lowercased()), text)
        XCTAssertNil(controller.preview)
    }
}

private struct NotificationControllerHost: UIViewControllerRepresentable {
    let controller: LevelUpNotificationContentController
    func makeUIViewController(context: Context) -> LevelUpNotificationContentController { controller }
    func updateUIViewController(_ uiViewController: LevelUpNotificationContentController, context: Context) {}
}
