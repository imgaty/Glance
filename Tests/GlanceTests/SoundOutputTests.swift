import CoreAudio
import Testing

@testable import Glance

@Suite("Sound output feedback")
@MainActor
struct SoundOutputTests {
    private let speakers = AudioOutput.Device(
        id: 0, name: "MacBook Pro Speakers", symbol: "speaker.wave.2.fill", transport: kAudioDeviceTransportTypeBuiltIn)

    @Test("The laptop control distinguishes muted, low, medium and high volume")
    func speakerLevels() {
        #expect(AudioOutput.controlSymbol(device: speakers, appLevel: 0, outputLevel: 1, muted: false) == "speaker.slash.fill")
        #expect(AudioOutput.controlSymbol(device: speakers, appLevel: 0.15, outputLevel: 1, muted: false) == "speaker.wave.1.fill")
        #expect(AudioOutput.controlSymbol(device: speakers, appLevel: 0.5, outputLevel: 1, muted: false) == "speaker.wave.2.fill")
        #expect(AudioOutput.controlSymbol(device: speakers, appLevel: 1, outputLevel: 1, muted: false) == "speaker.wave.3.fill")
        #expect(AudioOutput.controlSymbol(device: speakers, appLevel: 1, outputLevel: 1, muted: true) == "speaker.slash.fill")
    }

    @Test("The waves follow the Sound slider, not the Mac's volume, which only silences them at zero")
    func followsSlider() {
        // The slider at full is full, with the Mac's own volume anywhere above zero.
        for hardware in [0.15, 0.5, 0.8, 1.0] {
            #expect(AudioOutput.controlSymbol(device: speakers, appLevel: 1, outputLevel: hardware, muted: false) == "speaker.wave.3.fill")
            #expect(AudioOutput.shownLevel(appLevel: 1, outputLevel: hardware, muted: false) == 1)
        }
        #expect(AudioOutput.controlSymbol(device: speakers, appLevel: 0.5, outputLevel: 0.8, muted: false) == "speaker.wave.2.fill")
        #expect(AudioOutput.controlSymbol(device: speakers, appLevel: 0.2, outputLevel: 0.8, muted: false) == "speaker.wave.1.fill")
        #expect(AudioOutput.controlSymbol(device: speakers, appLevel: 1, outputLevel: 0, muted: false) == "speaker.slash.fill")
        #expect(AudioOutput.shownLevel(appLevel: 1, outputLevel: 0, muted: false) == 0)
        #expect(AudioOutput.shownLevel(appLevel: 1, outputLevel: 1, muted: true) == 0)
    }

    @Test("The speaker's level changes only where its waves do, so a drag doesn't redraw the player each move")
    func wavesOnly() {
        #expect(AudioOutput.waves(0) == 0)
        #expect(AudioOutput.waves(0.1) == AudioOutput.waves(0.33))
        #expect(AudioOutput.waves(0.34) == AudioOutput.waves(0.66))
        #expect(AudioOutput.waves(0.67) == AudioOutput.waves(1))
        #expect(Set([0.0, 0.2, 0.5, 0.9].map(AudioOutput.waves)).count == 4)
    }

    @Test("A fast run of moves ends on the last one, as each waits for the player to take the one before")
    func lastMoveSent() async throws {
        let volume = AppVolume.shared
        try #require(volume.app == nil)
        volume.followBenchPlayer()
        defer { volume.follow(app: nil, pid: 0) }
        // The made-up player takes 60 ms a volume: most of these wait, and only the last is kept.
        for level in [0.2, 0.5, 0.05, 0.8, 0.33, 1.0] { volume.set(level) }
        try await settle("The made-up player never got the last volume") { AppVolume.benchHas == 100 }
        // A moment later it's read back and found kept: nothing more is sent.
        try await Task.sleep(for: AppVolume.keptAfter + .milliseconds(150))
        #expect(AppVolume.benchHas == 100)
    }

    @Test("Headphones retain their device symbol when volume changes")
    func headphones() {
        let headphones = AudioOutput.Device(id: 0, name: "External Headphones", symbol: "headphones", transport: kAudioDeviceTransportTypeBuiltIn)
        for volume in [0.0, 0.15, 0.5, 1.0] {
            #expect(AudioOutput.controlSymbol(device: headphones, appLevel: volume, outputLevel: 1, muted: false) == "headphones")
        }
    }
}
