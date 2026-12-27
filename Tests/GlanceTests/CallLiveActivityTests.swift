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
        #expect(CallLiveActivity.status(in: line.replacingOccurrences(of: "stat=Ringing", with: "stat=Sending")) == .sending)
        #expect(CallLiveActivity.status(in: line.replacingOccurrences(of: "stat=Ringing", with: "stat=Active")) == .connected)
        #expect(CallLiveActivity.status(in: line.replacingOccurrences(of: "stat=Ringing", with: "stat=Held")) == .connected)
        #expect(CallLiveActivity.status(in: line.replacingOccurrences(of: "stat=Ringing", with: "stat=Disconnected")) == .ended)
        #expect(CallLiveActivity.status(in: #"{"eventMessage":"Incoming message of type CallDisconnected from destination"}"#) == .ended)
        #expect(CallLiveActivity.status(in: #"{"eventMessage":"something else entirely"}"#) == nil)
    }

    /// As the call service and Control Center wrote them for a call placed on 2026-12-03, cut short,
    /// with a made-up contact.
    static let dialRequest =
        #"{"processImagePath":"/System/Library/PrivateFrameworks/TelephonyUtilities.framework/callservicesd","eventMessage":"dialRequest: <TUDialRequest 0x79d534e940 dialType=Normal handles={(\n)} contactIdentifier=(null) provider=<TUCallProvider 0x79cc07e8a0 localizedName=Phone identifier=com.apple.coretelephony> displayContext: <TUCallDisplayContext 0x79cc07f0c0 name=Sam Taylor personNameComponents=<NSPersonNameComponents: 0x79d5668bb0> {givenName = Sam, familyName = Taylor} suggestedName=(null) label=mobile} cibl=0 isoCC=(null) stat=Idle tStat=0"}"#
    static func controlCenter(_ status: String, service: String = "p=com.apple.coretelephony initr=(null) svc=Telephony") -> String {
        #"{"eventMessage":"resolvedStatusChangedForCall <TUProxyCall 0x79625b9e00 \#(service) hdl=<TUHandle type=PhoneNumber, value=u:41Z1HRHekqOvAX0Q>> cibl=0 isoCC=(null) stat=\#(status) tStat=0 dR=0"}"#
    }

    @Test("Each of the log's lines says one thing: a status, a call dialled, a Live Activity over")
    func heard() {
        #expect(CallLiveActivity.heard(in: Self.dialRequest) == .dialled(name: "Sam Taylor"))
        // Its "stat=Idle" is the request's, not a call ending.
        #expect(CallLiveActivity.heard(in: Self.dialRequest.replacingOccurrences(of: "name=Sam Taylor", with: "name=(null)")) == .dialled(name: nil))
        #expect(CallLiveActivity.heard(in: Self.controlCenter("Sending")) == .status(.sending, phone: true))
        #expect(CallLiveActivity.heard(in: Self.controlCenter("Disconnected")) == .status(.ended, phone: true))
        #expect(
            CallLiveActivity.heard(in: Self.controlCenter("Sending", service: "p=com.apple.telephonyutilities.callservicesd.FaceTimeProvider svc=FaceTime"))
                == .status(.sending, phone: false))
        #expect(
            CallLiveActivity.heard(in: #"{"eventMessage":"Ending activity 8F46A136-3DD6-4247-B671-956A93A399CA.14244 for XPC participant content source <private>"}"#)
                == .activityEnded(pid: 14244))
        #expect(CallLiveActivity.heard(in: #"{"eventMessage":"Ending activity soon"}"#) == nil)
        #expect(CallLiveActivity.heard(in: "not a line of the log") == nil)
    }

    @Test("A call placed on the Mac is named as the call service describes its request")
    func dialledName() {
        #expect(CallLiveActivity.dialledName(in: "displayContext: <TUCallDisplayContext 0x1 name=Ana Sofia Reis personNameComponents=<x>") == "Ana Sofia Reis")
        #expect(CallLiveActivity.dialledName(in: "displayContext: <TUCallDisplayContext 0x1 name=+351 912 345 678 personNameComponents=<x>") == "+351 912 345 678")
        #expect(CallLiveActivity.dialledName(in: "displayContext: <TUCallDisplayContext 0x1 name=(null) personNameComponents=(null)") == nil)
        #expect(CallLiveActivity.dialledName(in: "suggestedName=Sam name=Sam") == nil)
    }

    @Test("A call placed on the Mac shows as soon as Control Center says so, named, until it's over")
    @MainActor func placed() {
        let calls = CallLiveActivity()
        var told: [CallPopup?] = []
        calls.changed = { told.append($0) }
        calls.simulateLog(Self.dialRequest)
        calls.simulateLog(Self.controlCenter("Sending"))
        #expect(calls.reading?.name == "Sam Taylor")
        #expect(calls.reading?.started == nil && calls.reading?.green == nil)
        #expect(calls.status == .sending)
        #expect(calls.status?.dialling == true)
        #expect(calls.placedOnMac)
        // Sending again changes nothing.
        calls.simulateLog(Self.controlCenter("Sending"))
        #expect(told.count == 1)
        calls.simulateLog(Self.controlCenter("Active"))
        #expect(calls.reading?.started != nil)
        #expect(calls.status?.dialling == false)
        calls.simulateLog(Self.controlCenter("Disconnected"))
        #expect(calls.reading == nil)
        #expect(!calls.placedOnMac)
        #expect(told.count == 3 && told.last == .some(nil))
    }

    @Test("A call under way goes back to the menu bar as it's chosen, and to the notch, as it stands, as that is, unless it's over")
    @MainActor func switchedMeanwhile() {
        var list: [String]? = ["com.example.kept"]
        var added: [String] = []
        let calls = CallLiveActivity(
            denyList: MenuBarDenyList(
                apps: [CallLiveActivity.bundle],
                store: .init(list: { list }, setList: { list = $0 }, added: { added }, setAdded: { added = $0 })), canPress: { true })
        var hidden: Bool { list?.contains(CallLiveActivity.bundle) == true }
        calls.follow(true)
        calls.heard(Self.dialRequest + "\n" + Self.controlCenter("Sending") + "\n" + Self.controlCenter("Active") + "\n")
        let started = calls.reading?.started
        #expect(started != nil && hidden)
        for _ in 0..<2 {
            calls.follow(false)
            #expect(!hidden)
            calls.follow(true)
            #expect(hidden)
            #expect(calls.reading?.name == "Sam Taylor" && calls.reading?.started == started)
        }
        calls.follow(false)
        calls.heard(Self.controlCenter("Disconnected") + "\n")
        #expect(calls.reading == nil && !hidden)
        calls.follow(true)
        #expect(calls.reading == nil && !hidden)
        calls.follow(false)
        #expect(list == ["com.example.kept"] && added.isEmpty)
    }

    @Test("A call placed on the Mac stays in the menu bar, to be ended there, while the notch can't press its buttons")
    @MainActor func leftToBeEnded() {
        var list: [String]?, added: [String] = [], allowed = false
        let calls = CallLiveActivity(
            denyList: MenuBarDenyList(
                apps: [CallLiveActivity.bundle],
                store: .init(list: { list }, setList: { list = $0 }, added: { added }, setAdded: { added = $0 })), canPress: { allowed })
        var hidden: Bool { list?.contains(CallLiveActivity.bundle) == true }
        func place() { calls.heard(Self.dialRequest + "\n" + Self.controlCenter("Sending") + "\n" + Self.controlCenter("Active") + "\n") }
        calls.follow(true)
        place()
        #expect(calls.reading?.name == "Sam Taylor" && !calls.pressable && !hidden)
        // Taken out of the notch and put back, it's no more hidden than it was.
        calls.follow(false)
        calls.follow(true)
        #expect(calls.reading != nil && !hidden)
        calls.heard(Self.controlCenter("Disconnected") + "\n")
        #expect(calls.reading == nil && !hidden)
        allowed = true
        place()
        #expect(calls.reading?.name == "Sam Taylor" && calls.pressable && hidden)
        calls.follow(false)
        #expect(!hidden)
    }

    @Test("The name, logged after Control Center's line, is put on the call; a FaceTime call isn't placed this way")
    @MainActor func namedLater() {
        let calls = CallLiveActivity()
        calls.simulateLog(Self.controlCenter("Sending"))
        #expect(calls.reading != nil && calls.reading?.name == nil)
        calls.simulateLog(Self.dialRequest)
        #expect(calls.reading?.name == "Sam Taylor")
        let faceTime = CallLiveActivity()
        faceTime.simulateLog(Self.controlCenter("Sending", service: "p=com.apple.telephonyutilities.callservicesd.FaceTimeProvider svc=FaceTime"))
        #expect(faceTime.reading == nil)
        #expect(faceTime.status == .sending)
        // A call coming in waits for its banner to be read.
        let incoming = CallLiveActivity()
        incoming.simulateLog(Self.controlCenter("Ringing"))
        #expect(incoming.reading == nil)
        #expect(incoming.status == .ringing)
    }

    @Test("Apple's call service on the microphone isn't a call answered while the log says it's dialled or ringing")
    func dialling() {
        let placed = CallPopup()
        #expect(CallWatch.connected(placed, microphone: true))
        #expect(!CallWatch.connected(placed, microphone: true, dialling: true))
        var answered = placed
        answered.started = .now
        #expect(CallWatch.connected(answered, microphone: false, dialling: true))
    }

    @Test("The call's part of its banner is found from where the window really is")
    func part() {
        let size = CGSize(width: 408, height: 960)
        let content = CGRect(x: 923.5, y: 34, width: 285, height: 70)
        // As on 2026-12-03: moved, but still where it opened when it was read.
        let opened = CGRect(origin: CGPoint(x: 903, y: 34), size: size)
        #expect(MenuBarBanners.part(content, of: opened) == CGRect(x: 20.5, y: 0, width: 285, height: 70))
        // Out of sight, with only its bottom point on the screen.
        let away = CGRect(origin: CGPoint(x: 903, y: -959), size: size)
        #expect(MenuBarBanners.part(content.offsetBy(dx: 0, dy: -993), of: away) == CGRect(x: 20.5, y: 0, width: 285, height: 70))
        // Where it was meant to be, read before it got there: not inside it.
        #expect(MenuBarBanners.part(content, of: away) == nil)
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
