import Foundation
import Testing
@testable import AuralDockPresentation

struct SmartNotchTests {
    @Test func selectionPrefersPlayingAndRetainsCurrentPlayer() {
        #expect(SmartNotchPolicy.preferredProvider(running: [.music, .spotify], playing: [.spotify], previous: .music) == .spotify)
        #expect(SmartNotchPolicy.preferredProvider(running: [.music, .spotify], playing: [.music, .spotify], previous: .spotify) == .spotify)
        #expect(SmartNotchPolicy.preferredProvider(running: [.music], playing: [.spotify], previous: .spotify) == .music)
        #expect(SmartNotchPolicy.preferredProvider(running: [], playing: [.music], previous: .music) == nil)
    }

    @Test func artworkRequiresTrustedHTTPSHost() {
        for invalid in ["http://i.scdn.co/image/1", "https://i.scdn.co.evil.test/image/1", "https://user@i.scdn.co/image/1", "https://i.scdn.co:9999/image/1", "file:///tmp/image"] {
            #expect(NotchMediaTrack(title: "Track", artist: "", playing: true, artworkURL: invalid).trustedArtworkURL == nil)
        }
        #expect(NotchMediaTrack(title: "Track", artist: "", playing: true, artworkURL: "https://i.scdn.co/image/1").trustedArtworkURL != nil)
    }

    @Test func peakDistinguishesUnavailableFromSilence() {
        #expect(SmartNotchPolicy.normalizedPeak(nil) == nil)
        #expect(SmartNotchPolicy.normalizedPeak(.nan) == nil)
        #expect(SmartNotchPolicy.normalizedPeak(-1) == 0)
        #expect(SmartNotchPolicy.normalizedPeak(0) == 0)
        #expect(SmartNotchPolicy.normalizedPeak(2) == 1)
    }

    @Test func legacyPreferencesDecodeWithoutNewKeys() throws {
        let original = try JSONEncoder().encode(FrontendPreferences())
        var legacy = try #require(JSONSerialization.jsonObject(with: original) as? [String: Any])
        legacy.removeValue(forKey: "smartNotchMediaEnabled")
        legacy.removeValue(forKey: "smartNotchOnlineArtwork")
        let restored = try JSONDecoder().decode(FrontendPreferences.self, from: JSONSerialization.data(withJSONObject: legacy))
        #expect(restored.smartNotchMediaEnabled == nil)
        #expect(restored.smartNotchOnlineArtwork == nil)
    }
}
