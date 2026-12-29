import IronroadCore
import Testing
@testable import Ironroad

@Suite("Device words")
struct DeviceWordsTests {
    @Test("The hardware names the device, whatever the size of its window", arguments: [
        ("iPhone18,2", "iPhone"), ("iPad16,3", "iPad"), ("iPad14,1", "iPad"), ("Watch7,5", "Apple Watch"), ("arm64", "iPhone")
    ])
    func kinds(model: String, kind: String) {
        #expect(DeviceWords.kind(ofModel: model) == kind)
    }

    @Test("Sentences that have always said phone still do, and only on a phone")
    func plainKinds() {
        #expect(DeviceWords.plainKind("iPhone") == "phone")
        #expect(DeviceWords.plainKind("iPad") == "iPad")
    }

    @Test("Where heart-rate readings stay is named for the device that holds them")
    func healthSentences() {
        #expect(CardioAwardConnectionState.active.detail(on: "iPhone").contains("stay on this iPhone"))
        #expect(CardioAwardConnectionState.active.detail(on: "iPad").contains("stay on this iPad"))
        #expect(SleepRecoveryConnectionState.active.detail(on: "iPad").contains("on this iPad"))
    }
}
