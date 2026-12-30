import IronroadCore
import SwiftUI
import Testing
import XCTest
@testable import Ironroad

@MainActor
final class PhoneBodyMassPresentationTests: XCTestCase {
    func testCurrentAverageAndRawLatestHaveDistinctDates() async throws {
        try ReleaseCheck.leavesOut("reads the words about a weight")
        let fixture = MassModelFixture()
        defer { fixture.close() }
        await fixture.model.refresh()
        let host = try makeHost(fixture.model)
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "body-weight-current-average-and-latest",
            until: { text in ["80 kg", "90 kg", "7-day average", "latest measurement", "last saved", "measured",
                              "record weight"].allSatisfy(text.contains) })
        XCTAssertTrue(text.contains("80 kg") && text.contains("90 kg"), text)
        XCTAssertTrue(text.contains("7-day average") && text.contains("latest measurement"), text)
        XCTAssertTrue(text.contains("last saved") && text.contains("measured"), text)
        XCTAssertTrue(text.contains("record weight"), text)
    }

    func testConfiguredFallbackDoesNotInventAMeasurement() async throws {
        try ReleaseCheck.leavesOut("reads the words about a weight")
        let fixture = MassModelFixture()
        defer { fixture.close() }
        await fixture.api.setReadState(.init(asOf: Date(timeIntervalSince1970: 2_000),
            averageKilograms: 30, latest: nil, source: .configured))
        await fixture.model.refresh()
        let host = try makeHost(fixture.model)
        defer { host.close() }
        try await settle()
        let text = try await host.renderedText(test: self, name: "body-weight-configured-default",
            until: { text in ["30 kg", "server default", "no measurement used yet"].allSatisfy(text.contains) })
        XCTAssertTrue(text.contains("30 kg") && text.contains("server default"), text)
        XCTAssertTrue(text.contains("no measurement used yet"), text)
        XCTAssertFalse(text.contains("7-day average"), text)
    }

    func testOfflineCacheRetainsLastKnownMeasurementAndPhoneReadTime() async throws {
        let fixture = MassModelFixture()
        defer { fixture.close() }
        await fixture.api.setReadState(massStateFixture(asOf: Date(timeIntervalSince1970: 900_000),
            average: 90, latestKg: 90))
        await fixture.model.refresh()
        await fixture.api.failRead(.transport)
        let restored = fixture.makeModel()
        restored.setActive(true)
        defer { restored.setActive(false) }
        await restored.refresh()
        let host = try makeHost(restored)
        defer { host.close() }
        try await settle()
        let text = try await host.renderedText(test: self, name: "body-weight-offline-last-recorded",
            until: { text in ["90 kg", "using your last recorded weight", "last updated", "reach the server"]
                .allSatisfy(text.contains) })
        XCTAssertTrue(text.contains("90 kg") && text.contains("using your last recorded weight"), text)
        XCTAssertTrue(text.contains("last updated") && text.contains("reach the server"), text)
        XCTAssertFalse(text.contains("hevy synced") || text.contains("weight recorded."), text)
    }

    func testExactSevenDayBoundaryUsesLastRecordedWeight() async throws {
        try ReleaseCheck.leavesOut("reads the words about a weight")
        for offset in [-0.001, 0.0] {
            let fixture = MassModelFixture()
            defer { fixture.close() }
            // The fixture's latest measurement is at 1,000. The server's
            // averaging window excludes its exact seven-day lower boundary.
            await fixture.api.setReadState(massStateFixture(
                asOf: Date(timeIntervalSince1970: 1_000 + 7 * 86_400 + offset),
                average: 90, latestKg: 90))
            await fixture.model.refresh()
            let host = try makeHost(fixture.model)
            defer { host.close() }
            try await settle()
            let text = try host.renderedText(test: self, name: "body-weight-seven-day-boundary-\(offset)")
            XCTAssertEqual(text.contains("using your last recorded weight"), offset == 0, text)
            XCTAssertEqual(text.contains("7-day average"), offset < 0, text)
        }
    }

    func testUnknownWriteStaysPendingUntilMatchingReceiptArrives() async throws {
        let fixture = MassModelFixture()
        defer { fixture.close() }
        await fixture.api.loseNextResponse()
        await fixture.model.save(kilograms: 82.4, measuredAt: fixture.measurementDate)
        let host = try makeHost(fixture.model)
        defer { host.close() }
        try await settle()
        let pending = try host.renderedText(test: self, name: "body-weight-unknown-result-pending")
        XCTAssertTrue(pending.contains("waiting for confirmation") && pending.contains("82.4 kg"), pending)
        XCTAssertTrue(pending.contains("retry keeps this same measurement"), pending)
        XCTAssertFalse(pending.contains("weight recorded."), pending)
        await fixture.model.retryPending()
        try await settle()
        let confirmed = try host.renderedText(test: self, name: "body-weight-confirmed-reading")
        XCTAssertTrue(confirmed.contains("weight recorded."), confirmed)
        XCTAssertFalse(confirmed.contains("waiting for confirmation"), confirmed)
    }

    func testStorageFailureDoesNotClaimADurableSave() async throws {
        let fixture = MassModelFixture()
        defer { fixture.close() }
        fixture.persistence.failSave = true
        await fixture.model.save(kilograms: 82.4, measuredAt: fixture.measurementDate)
        let host = try makeHost(fixture.model)
        defer { host.close() }
        try await settle()
        let text = try host.renderedText(test: self, name: "body-weight-unwritten-intent")
        XCTAssertTrue(text.contains("could not be saved on this phone") && text.contains("retry"), text)
        XCTAssertFalse(text.contains("saved on this phone for retry") || text.contains("weight recorded."), text)
    }

    func testConfirmedWriteWithUnclearedRetryKeepsBothFacts() async throws {
        let fixture = MassModelFixture()
        defer { fixture.close() }
        fixture.persistence.failRemove = true
        await fixture.model.save(kilograms: 82.4, measuredAt: fixture.measurementDate)
        let host = try makeHost(fixture.model)
        defer { host.close() }
        try await settle()
        let text = try host.renderedText(test: self, name: "body-weight-confirmed-retirement-pending")
        XCTAssertTrue(text.contains("weight recorded.") && text.contains("could not be cleared"), text)
        XCTAssertFalse(text.contains("waiting for confirmation"), text)
    }

    /// iOS 27 floats the keyboard's Done button over the page, just above the keyboard.
    func testTheWeightBeingTypedMovesUpClearOfTheKeyboardAndItsDoneButton() async throws {
        try ReleaseCheck.leavesOut("measures a field above the keyboard")
        let fixture = MassModelFixture()
        defer { fixture.close() }
        await fixture.model.refresh()
        let host = try WorkoutViewHost.settingsPanel(PhoneBodyMassScreen(store: fixture.model, refresh: {}))
        defer { host.close() }
        try await settle()
        let (field, keyboard) = try await host.typing(inField: { _ in true }, called: "weight", clearance: 60)
        XCTAssertLessThan(field.maxY, keyboard.minY - 60)
    }

    private func makeHost(_ store: PhoneBodyMassStore) throws -> WorkoutViewHost {
        try WorkoutViewHost(NavigationStack {
            PhoneBodyMassScreen(store: store, refresh: {})
        }.ignoresSafeArea(.keyboard).environment(\.locale, Locale(identifier: "en_GB")).preferredColorScheme(.dark))
    }

    private func settle() async throws { try await Task.sleep(for: .milliseconds(350)) }
}

@Suite("Manual weight form input")
struct PhoneBodyMassFormInputTests {
    @Test("The active decimal separator is respected without reinterpreting grouping or trailing text")
    func localeAndAmbiguousInput() {
        #expect(PhoneBodyMassFormInput.kilograms(from: "82.4", locale: Locale(identifier: "en_GB")) == 82.4)
        #expect(PhoneBodyMassFormInput.kilograms(from: "82,4", locale: Locale(identifier: "de_DE")) == 82.4)
        for value in ["82,4", "1,234", "82.4kg", "NaN", "39.9", "250.1", "", "82..4"] {
            #expect(PhoneBodyMassFormInput.kilograms(from: value, locale: Locale(identifier: "en_GB")) == nil)
        }
        for value in ["40", "250"] {
            #expect(PhoneBodyMassFormInput.kilograms(from: value, locale: Locale(identifier: "en_GB")) != nil)
        }
    }
}
