import Foundation

enum TrackSource: String, Codable {
    case local      // audio file imported into the app's Documents folder
    case preview    // official 30-second iTunes preview
    case podcast    // podcast episode streamed from its RSS feed
    case metadata   // title/artist only; tapping opens an external search
}

struct Track: Identifiable, Codable, Hashable {
    var id: String
    var title: String
    var artist: String
    var album: String
    var duration: Double?
    var artworkURL: String?
    var artworkFileName: String?
    var source: TrackSource
    var fileName: String?     // local tracks: file name inside Documents/Music
    var streamURL: String?    // preview / podcast tracks
    // Metadata tracks imported from a backup (e.g. Apollo CSV): the exact
    // external song link, opened on tap instead of a search. Optional with
    // a default, so library.json files saved before this field existed
    // still decode (missing key -> nil) and old Track(...) calls compile.
    var externalURL: String? = nil
    // Imported from Spotify / Apple Music: exact song links there.
    // Optional with defaults, so older library.json files still decode.
    var spotifyURL: String? = nil
    var appleMusicURL: String? = nil

    var isPlayableInApp: Bool {
        switch source {
        case .local: return fileName != nil
        case .preview, .podcast: return streamURL != nil
        case .metadata: return false
        }
    }

    /// The YouTube video ID when this track has an exact YouTube link
    /// (Apollo backup / cleaned playlists), from the `yt-<id>` track
    /// ID or the external URL. Enables full in-app playback through
    /// YouTube's official embed player.
    var youtubeVideoID: String? {
        if id.hasPrefix("yt-") {
            let candidate = String(id.dropFirst(3))
            if candidate.count == 11 { return candidate }
        }
        guard let externalURL = externalURL,
              let components = URLComponents(string: externalURL) else { return nil }
        if let host = components.host,
           host.contains("youtube.com") || host.contains("youtu.be") {
            if let value = components.queryItems?
                .first(where: { $0.name == "v" })?.value, value.count == 11 {
                return value
            }
            let last = components.path.split(separator: "/").last.map(String.init)
            if let last = last, last.count == 11 { return last }
        }
        return nil
    }

    var sourceLabel: String {
        switch source {
        case .local: return "Local file"
        case .preview: return "Preview · 30 sec"
        case .podcast: return "Podcast"
        case .metadata:
            if youtubeVideoID != nil { return "Full song · YouTube" }
            if externalURL != nil { return "Opens YouTube link" }
            if spotifyURL != nil { return "Opens Spotify" }
            if appleMusicURL != nil { return "Opens Apple Music" }
            return "Opens YouTube Music search"
        }
    }

    /// Where tapping a metadata track goes: the exact imported link when
    /// one was provided, otherwise a YouTube Music search.
    var metadataOpenURL: URL? {
        for candidate in [externalURL, spotifyURL, appleMusicURL] {
            if let candidate = candidate,
               let url = URL(string: candidate),
               let scheme = url.scheme, scheme == "http" || scheme == "https" {
                return url
            }
        }
        return youtubeMusicSearchURL
    }

    var youtubeMusicSearchURL: URL? {
        let query = artist.isEmpty ? title : "\(artist) \(title)"
        var components = URLComponents(string: "https://music.youtube.com/search")
        components?.queryItems = [URLQueryItem(name: "q", value: query)]
        return components?.url
    }
}

struct Playlist: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    // Optional so library.json files saved before YouTube sync existed
    // still decode (missing keys -> nil). syncToYouTube nil = off,
    // unless the known-playlist migration turns it on. Declared before
    // tracks so embedded playlists can pass them in order; existing
    // Playlist(id:name:tracks:) calls still compile.
    var youtubePlaylistID: String? = nil
    var syncToYouTube: Bool? = nil
    var tracks: [Track]

    var syncEnabled: Bool { syncToYouTube ?? false }
}

/// One song waiting to be added to a linked YouTube playlist.
/// Persisted, so adds made offline or before connecting still sync.
struct PendingYouTubeSync: Identifiable, Codable, Hashable {
    var id: String
    var localPlaylistID: String
    var youtubePlaylistID: String
    var track: Track
    var createdAt: Double
    var attempts: Int
    var lastError: String?
}

struct Podcast: Identifiable, Hashable {
    var id: String
    var title: String
    var author: String
    var artworkURL: String?
    var feedURL: String
}

struct ChartSong: Identifiable, Hashable {
    var id: String
    var title: String
    var artist: String
    var artworkURL: String?
    var appleMusicURL: String?
}

enum PlayerStyle: String, CaseIterable, Identifiable {
    case bold = "Bold"
    case standard = "Standard"
    case material = "Material"
    case vinyl = "Vinyl"
    case retro = "Retro"
    var id: String { rawValue }
    var blurb: String {
        switch self {
        case .bold: return "Full-screen artwork, swipe gestures"
        case .standard: return "Clean glass controls"
        case .material: return "Big colourful controls"
        case .vinyl: return "Spinning turntable"
        case .retro: return "Pocket player with click wheel"
        }
    }
}

enum HomeSection: String, CaseIterable, Identifiable {
    case chart = "Charts"
    case quickPicks = "Quick Picks"
    case moods = "Moods & Genres"
    case playlist5 = "Featured Playlist"
    case recent = "Recently Played"
    case favourites = "Favourites"
    var id: String { rawValue }
}

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"
    var id: String { rawValue }
}

enum RepeatMode: String {
    case off, all, one
}

func formatTime(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "0:00" }
    let total = Int(seconds)
    let hours = total / 3600
    let minutes = (total % 3600) / 60
    let secs = total % 60
    if hours > 0 {
        return String(format: "%d:%02d:%02d", hours, minutes, secs)
    }
    return String(format: "%d:%02d", minutes, secs)
}
