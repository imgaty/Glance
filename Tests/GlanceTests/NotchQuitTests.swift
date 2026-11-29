import Testing

@testable import Glance

@Suite("The music's app quitting")
struct NotchQuitTests {
    @Test("Only the music's own app quitting folds the closed player at once; a pause keeps its moment")
    func quit() {
        #expect(NotchController.quitFoldsAtOnce(quit: "com.spotify.client", source: "com.spotify.client"))
        #expect(!NotchController.quitFoldsAtOnce(quit: "com.apple.Safari", source: "com.spotify.client"))
        #expect(!NotchController.quitFoldsAtOnce(quit: "com.spotify.client", source: nil))
    }
}
