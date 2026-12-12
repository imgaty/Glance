import Testing

@testable import Glance

@Suite("AirDrop send completion")
struct AirDropCompletionTests {
    @Test("Reaching or reading beyond EOF never claims delivery or removes an available Stop", arguments: [Int64(990), 999, 1000, 1200])
    func unconfirmedEnd(offset: Int64) {
        let file = AirDropSendWatch.OpenFile(descriptor: 7, path: "/fixture/movie.mov", offset: offset, size: 1000)
        let shown = AirDropShown(id: "fixture", sender: "", fraction: AirDropSendWatch.displayedFraction(of: file), sending: true, canStop: true)
        #expect(shown.fraction <= 0.99)
        #expect(!shown.done)
        #expect(shown.offersStop)
    }

    @Test("A file going out leaves the notch as the menu bar is chosen, and comes back as far along as it is, unless it's over")
    @MainActor
    func switchedWhileSending() {
        var enabled = true
        let watch = AirDropWatch(isEnabled: { enabled }, hidesNotices: false)
        func sent(_ fraction: Double) -> AirDropShown {
            AirDropShown(id: "one", sender: "", preview: nil, fraction: fraction, sending: true, file: "Notes.pdf", canStop: false)
        }
        watch.sending(sent(0.2))
        #expect(watch.transfer?.fraction == 0.2)
        enabled = false
        watch.settingsChanged()
        #expect(watch.transfer == nil)
        watch.sending(sent(0.6))
        #expect(watch.transfer == nil)
        enabled = true
        watch.settingsChanged()
        #expect(watch.transfer?.fraction == 0.6)
        enabled = false
        watch.settingsChanged()
        watch.sending(nil)
        enabled = true
        watch.settingsChanged()
        #expect(watch.transfer == nil)
    }

    @Test("Ordinary file-read progress remains useful without inventing progress for an empty file")
    func intermediateProgress() {
        let half = AirDropSendWatch.OpenFile(descriptor: 7, path: "/fixture/movie.mov", offset: 500, size: 1000)
        let empty = AirDropSendWatch.OpenFile(descriptor: 8, path: "/fixture/empty.txt", offset: 0, size: 0)
        #expect(AirDropSendWatch.displayedFraction(of: half) == 0.5)
        #expect(AirDropSendWatch.displayedFraction(of: empty) == 0)
    }
}
