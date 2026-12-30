import Foundation
import IronroadCore
import Observation

/// The Watch, as an iPad's workout has it. It may join the iPad itself, with no iPhone anywhere near. The player's iPhone,
/// where that is turned on, can also open Ironroad on the Watch, which nothing on an iPad can. Both are tried.
@MainActor @Observable
final class PadBesideLinks: BesideLink {
    /// The Watch by itself, and the Watch through the iPhone.
    private let watch: PadBesideLink, phone: PadBesideLink
    @ObservationIgnored private var voice: AsyncStream<HeartRateReading>.Continuation?
    @ObservationIgnored private var listening: [Task<Void, Never>] = []

    init(watch: PadBesideLink, phone: PadBesideLink) {
        self.watch = watch
        self.phone = phone
    }

    /// The app's own, for the player signed in on this iPad.
    static func make(settings: ConnectionSettings) -> PadBesideLinks {
        PadBesideLinks(watch: PadBesideLink(radio: BluetoothHost(NearbyService.pad), key: { NearbyWatchKey().onPad(settings.accountScope) }, trial: .shared),
                       phone: PadBesideLink(radio: BluetoothSeeker(), key: { NearbyKeys.keychain.read(settings.accountScope) }, trial: .shared))
    }

    func onRowCommand(_ receive: @escaping (BesideRowCommand) -> Void) {
        watch.rowCommand = receive
        phone.rowCommand = receive
    }

    var state: BesideLinkState {
        let both = [watch.state, phone.state]
        if both.contains(.helping) { return .helping }
        // Nobody asks a Watch that joins by itself. One that has not is no Watch that failed to come.
        if phone.state == .asking { return .asking }
        return both.contains(.lost) ? .lost : .none
    }

    var latest: HeartRateReading? { [watch.latest, phone.latest].compactMap { $0 }.max { $0.at < $1.at } }
    var isReady: Bool { watch.isReady }

    // An authenticated phone can ask its Watch to open the row. Only the
    // direct connection is evidence for the general "Watch connected" notice.
    var canOfferRow: Bool { watch.isReady || phone.isReady }
    func prepareRowRelay() { phone.prepare() }
    func standDownRowRelay() { phone.standDown() }

    func prepare() { watch.prepare() }
    func standDown() {
        watch.standDown()
        phone.standDown()
    }

    func readings() -> AsyncStream<HeartRateReading> {
        voice?.finish()
        listening.forEach { $0.cancel() }
        let (stream, voice) = AsyncStream.makeStream(of: HeartRateReading.self)
        self.voice = voice
        listening = [watch.readings(), phone.readings()].map { readings in Task { for await reading in readings { voice.yield(reading) } } }
        return stream
    }

    func ask(_ state: BesideState) async {
        await watch.ask(state)
        // A Watch that is here already needs nobody to call it.
        if !watch.isReady { await phone.ask(state) }
    }

    func send(_ state: BesideState) async {
        await watch.send(state)
        await phone.send(state)
    }

    func end(_ state: BesideState) async {
        await watch.end(state)
        await phone.end(state)
    }
}
