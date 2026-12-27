import Foundation

// Shareable build: no preloaded library. First launch starts with an
// empty library; import your own music from Library (Apollo backup /
// CSV / JSON / ZIP, Spotify, Apple Music, paste a tracklist, or local
// audio files). These stubs keep the Home/Library shortcuts compiling;
// they simply show nothing until you import a playlist.
enum EmbeddedLibrary {
    static let playlists: [Playlist] = []
    static let history: [Track] = []
}

enum EmbeddedPlaylist {
    static let name = "Featured Playlist"
    static var tracks: [Track] { [] }
}
