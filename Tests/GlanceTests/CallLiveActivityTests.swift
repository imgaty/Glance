import Foundation
import Testing

@testable import Glance

/// A call through the iPhone on macOS 27.3, shown by the Mac's call service as a Live Activity,
/// which the notch stands in for (the user, 2026-11-29: the notch only, with its buttons).
@Suite("Calls from the menu bar's Live Activity")
struct CallLiveActivityTests {
    @Test("The call's status is read from Control Center's lines in the system log")
    func status() {
        let line = #"{"eventMessage":"resolvedStatusChangedForCall <TUProxyCall 0x7722068a00 p=com.apple.coretelephony svc=Telephony> cibl=0 isoCC=pt stat=Ringing tStat=0"}"#
        #expect(CallLiveActivity.status(in: line) == .ringing)
        #expect(CallLiveActivity.status(in: line.replacingOccurrences(of: "stat=Ringing", with: "stat=Active")) == .connected)
        #expect(CallLiveActivity.status(in: line.replacingOccurrences(of: "stat=Ringing", with: "stat=Held")) == .connected)
        #expect(CallLiveActivity.status(in: line.replacingOccurrences(of: "stat=Ringing", with: "stat=Disconnected")) == .ended)
        #expect(CallLiveActivity.status(in: #"{"eventMessage":"Incoming message of type CallDisconnected from destination"}"#) == .ended)
        #expect(CallLiveActivity.status(in: #"{"eventMessage":"something else entirely"}"#) == nil)
    }

    @Test("Its banner shows no time: answered, it's connected from then")
    func answered() {
        var popup = CallPopup(name: "Sam", detail: "From Your iPhone", red: CGPoint(x: 0.71, y: 0.5), green: CGPoint(x: 0.88, y: 0.5))
        #expect(!CallWatch.connected(popup, microphone: false))
        popup.green = nil
        popup.started = .now
        #expect(CallWatch.connected(popup, microphone: false))
    }
}
