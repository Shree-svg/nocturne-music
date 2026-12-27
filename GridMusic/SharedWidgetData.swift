import Foundation
import AppIntents
#if canImport(ActivityKit)
import ActivityKit
#endif

/// Data shared between the Nocturne app and its widget extension via
/// the App Group below. This file is compiled into BOTH targets, so it
/// must not reference app-only types (Track, LibraryStore, ...).
/// Everything degrades gracefully: if the App Group entitlement is
/// missing (e.g. removed for free signing), reads return empty
/// snapshots and writes are no-ops instead of crashing.
enum NocturneShared {
    static let appGroupID = "group.com.example.nocturne"

    static var defaults: UserDefaults? {
        UserDefaults(suiteName: appGroupID)
    }

    private static let nowPlayingKey = "widget.nowPlaying"
    private static let recentKey = "widget.recentTracks"
    private static let playlistsKey = "widget.playlists"
    private static let commandKey = "widget.pendingCommand"
    private static let commandDateKey = "widget.pendingCommandDate"

    static func writeNowPlaying(_ snapshot: WidgetTrackSnapshot?) {
        guard let defaults = defaults else { return }
        if let snapshot = snapshot,
           let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: nowPlayingKey)
        } else {
            defaults.removeObject(forKey: nowPlayingKey)
        }
    }

    static func readNowPlaying() -> WidgetTrackSnapshot? {
        guard let data = defaults?.data(forKey: nowPlayingKey) else { return nil }
        return try? JSONDecoder().decode(WidgetTrackSnapshot.self, from: data)
    }

    static func writeRecent(_ tracks: [WidgetTrackSnapshot]) {
        guard let defaults = defaults,
              let data = try? JSONEncoder().encode(Array(tracks.prefix(8))) else { return }
        defaults.set(data, forKey: recentKey)
    }

    static func readRecent() -> [WidgetTrackSnapshot] {
        guard let data = defaults?.data(forKey: recentKey),
              let tracks = try? JSONDecoder().decode([WidgetTrackSnapshot].self,
                                                     from: data) else { return [] }
        return tracks
    }

    static func writePlaylists(_ playlists: [WidgetPlaylistSnapshot]) {
        guard let defaults = defaults,
              let data = try? JSONEncoder().encode(Array(playlists.prefix(8))) else { return }
        defaults.set(data, forKey: playlistsKey)
    }

    static func readPlaylists() -> [WidgetPlaylistSnapshot] {
        guard let data = defaults?.data(forKey: playlistsKey),
              let playlists = try? JSONDecoder().decode([WidgetPlaylistSnapshot].self,
                                                        from: data) else { return [] }
        return playlists
    }

    /// Widget / Live Activity buttons cannot reach the player directly,
    /// so intents drop a timestamped command here and also post a
    /// notification (AudioPlaybackIntent runs in the app process).
    /// ContentView consumes fresh commands on appear and on notify.
    static func postCommand(_ command: String) {
        defaults?.set(command, forKey: commandKey)
        defaults?.set(Date().timeIntervalSince1970, forKey: commandDateKey)
        NotificationCenter.default.post(
            name: Notification.Name("nocturne.widgetCommand"),
            object: nil, userInfo: ["command": command])
    }

    static func consumeFreshCommand() -> String? {
        guard let defaults = defaults,
              let command = defaults.string(forKey: commandKey) else { return nil }
        let stamp = defaults.double(forKey: commandDateKey)
        defaults.removeObject(forKey: commandKey)
        defaults.removeObject(forKey: commandDateKey)
        guard Date().timeIntervalSince1970 - stamp < 15 else { return nil }
        return command
    }
}

struct WidgetTrackSnapshot: Codable, Hashable {
    var id: String
    var title: String
    var artist: String
    var artworkURL: String?
    /// Small JPEG for local-file artwork (remote artwork uses the URL).
    var artworkData: Data?
    var isPlaying: Bool
    var duration: Double
    var elapsed: Double
    var updatedAt: Double

    static let placeholder = WidgetTrackSnapshot(
        id: "placeholder", title: "Nocturne Music",
        artist: "Tap to open your library", artworkURL: nil,
        artworkData: nil, isPlaying: false, duration: 0, elapsed: 0,
        updatedAt: 0)
}

struct WidgetPlaylistSnapshot: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var trackCount: Int
    var artworkURL: String?

    /// nocturne://playlist/<id> — routed by host in ContentView so the
    /// Spotify OAuth callback (nocturne://spotify-callback) is untouched.
    var deepLink: URL? {
        let encoded = id.addingPercentEncoding(
            withAllowedCharacters: .urlPathAllowed) ?? id
        return URL(string: "nocturne://playlist/\(encoded)")
    }
}

// MARK: - Interactive widget / Live Activity intents

struct TogglePlayPauseIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Play or Pause"
    static var description = IntentDescription(
        "Play or pause the current Nocturne Music track.")

    func perform() async throws -> some IntentResult {
        NocturneShared.postCommand("togglePlayPause")
        return .result()
    }
}

struct NextTrackIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Next Track"
    static var description = IntentDescription(
        "Skip to the next track in Nocturne Music.")

    func perform() async throws -> some IntentResult {
        NocturneShared.postCommand("nextTrack")
        return .result()
    }
}

struct PreviousTrackIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Previous Track"
    static var description = IntentDescription(
        "Go back to the previous track in Nocturne Music.")

    func perform() async throws -> some IntentResult {
        NocturneShared.postCommand("previousTrack")
        return .result()
    }
}

// MARK: - Live Activity attributes (shared app + widget extension)

#if canImport(ActivityKit)
struct NocturneActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var artist: String
        var artworkURL: String?
        var isPlaying: Bool
        var duration: Double
        /// When playback of this track (re)started, adjusted for the
        /// current position, so the widget can render a live timer
        /// interval without frequent updates.
        var startedAt: Date
        var elapsed: Double
    }

    var appName: String = "Nocturne Music"
}
#endif
