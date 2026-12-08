import Foundation

public enum NotchMediaProvider: String, CaseIterable, Codable, Sendable {
    case music = "com.apple.Music"
    case spotify = "com.spotify.client"

    public var title: String { self == .music ? "Music" : "Spotify" }
}

public struct NotchMediaTrack: Codable, Equatable, Sendable {
    public let title: String
    public let artist: String
    public let playing: Bool
    public let artworkURL: String?

    public init(title: String, artist: String, playing: Bool, artworkURL: String? = nil) {
        self.title = title
        self.artist = artist
        self.playing = playing
        self.artworkURL = artworkURL
    }

    public var trustedArtworkURL: URL? {
        guard let artworkURL, let url = URL(string: artworkURL),
              url.scheme == "https", url.user == nil, url.password == nil,
              url.port == nil, url.host == "i.scdn.co" else { return nil }
        return url
    }
}

public enum NotchMediaCommand: String, Sendable {
    case previous = "previousTrack", toggle = "playpause", next = "nextTrack"
}

public enum SmartNotchPolicy {
    /// Playing sources first, then retain the last available player; deterministic fallback.
    public static func preferredProvider(running: Set<NotchMediaProvider>,
                                         playing: Set<NotchMediaProvider>,
                                         previous: NotchMediaProvider?) -> NotchMediaProvider? {
        let active = running.intersection(playing)
        if let previous, active.contains(previous) { return previous }
        if let next = NotchMediaProvider.allCases.first(where: active.contains) { return next }
        if let previous, running.contains(previous) { return previous }
        return NotchMediaProvider.allCases.first(where: running.contains)
    }

    public static func normalizedPeak(_ peak: Double?) -> Double? {
        guard let peak, peak.isFinite else { return nil }
        return min(1, max(0, peak))
    }
}
