import Foundation
import XCTest

/// The made-up routines on the practice server reach the real app's planner.
/// Run by `tools/qa/check_train.py phone`; skipped everywhere else.
@MainActor
final class IronroadPracticeRoutinesTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() { continueAfterFailure = false }

    override func tearDown() { app?.terminate(); app = nil }

    func testPracticeRoutinesReachThePlanner() throws {
        let server = try PracticeServer()
        let environment = ProcessInfo.processInfo.environment
        let id = try XCTUnwrap(environment["IRONROAD_PRACTICE_ROUTINE_ID"])
        let title = try XCTUnwrap(environment["IRONROAD_PRACTICE_ROUTINE_TITLE"])

        app = XCUIApplication()
        app.launchArguments = ["--ironroad-home-first"]
        app.launch()
        try server.connect(app, in: self)

        tap("phone.home.forecast.toggle")
        tap("phone.home.forecast.set-up")
        tap("phone.forecast.plan.add")
        XCTAssertTrue(element("phone.forecast.picker").waitForExistence(timeout: 15))
        // On iPhone the sheet's own identifier replaces the search field's.
        let search = app.textFields.matching(NSPredicate(format: "identifier BEGINSWITH 'phone.forecast.picker'")).firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 15))
        search.tap()
        search.typeText(title)
        XCTAssertTrue(element("phone.forecast.picker.routine." + id).waitForExistence(timeout: 15),
                      "The practice server's routines did not reach the planner.")
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "A practice routine in the planner"
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// What later parts of Train lean on to try a workout with no signal. A
    /// server that is still running refuses to be started, so a start that is
    /// accepted shows that the stop was real.
    func testTheServerCanBeStoppedAndStarted() async throws {
        let server = try PracticeServer()
        try await server.stop()
        try await server.start()
        try await server.takeHevyDown()
        do {
            try await server.start()
            XCTFail("A running server was started again.")
        } catch PracticeServer.Failure.controlRefused(_, let status) {
            XCTAssertEqual(status, 500)
        }
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func tap(_ identifier: String) {
        let control = element(identifier)
        XCTAssertTrue(control.waitForExistence(timeout: 15), "Missing \(identifier)")
        control.tap()
    }
}
