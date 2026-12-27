import Foundation
import UIKit
#if canImport(ActivityKit)
import ActivityKit
#endif
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Live Activity / Dynamic Island now-playing, plus publishing the
/// shared snapshots the home/lock-screen widgets read. All calls are
/// safe no-ops when Live Activities are disabled in Settings, denied
/// by the system, or the App Group entitlement is absent.
final class LiveActivityManager {
    static let shared = LiveActivityManager()
    private init() {}

    private var lastSyncKey = ""

    var enabled: Bool {
        UserDefaults.standard.object(forKey: "liveActivityEnabled") as? Bool ?? true
    }

    func sync(track: Track?, isPlaying: Bool,
              currentTime: Double, duration: Double) {
        publishWidgetData(track: track, isPlaying: isPlaying,
                          currentTime: currentTime, duration: duration)
        #if canImport(ActivityKit)
        guard enabled, let track = track else {
            if track == nil { end() }
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let state = NocturneActivityAttributes.ContentState(
            title: track.title,
            artist: track.artist,
            artworkURL: track.artworkURL,
            isPlaying: isPlaying,
            duration: duration,
            startedAt: Date().addingTimeInterval(-max(0, currentTime)),
            elapsed: max(0, currentTime))
        // Avoid spamming ActivityKit on every progress tick: only
        // track / play-state / seek-sized changes are pushed. The
        // widget renders progress from startedAt + duration itself.
        let key = "\(track.id)|\(isPlaying)|\(Int(currentTime / 5))"
        guard key != lastSyncKey else { return }
        lastSyncKey = key
        Task {
            if let activity = Activity<NocturneActivityAttributes>.activities.first {
                await activity.update(
                    ActivityContent(state: state, staleDate: nil))
            } else {
                _ = try? Activity.request(
                    attributes: NocturneActivityAttributes(),
                    content: ActivityContent(state: state, staleDate: nil),
                    pushType: nil)
            }
        }
        #endif
    }

    func end() {
        lastSyncKey = ""
        NocturneShared.writeNowPlaying(nil)
        reloadWidgets()
        #if canImport(ActivityKit)
        Task {
            for activity in Activity<NocturneActivityAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        #endif
    }

    // MARK: Widget snapshots

    func publishWidgetData(track: Track?, isPlaying: Bool,
                           currentTime: Double, duration: Double) {
        if let track = track {
            var artworkData: Data? = nil
            if track.artworkURL == nil,
               let image = LibraryStore.localArtworkImage(for: track),
               let data = image.jpegData(compressionQuality: 0.6),
               data.count < 300_000 {
                artworkData = data
            }
            NocturneShared.writeNowPlaying(WidgetTrackSnapshot(
                id: track.id, title: track.title, artist: track.artist,
                artworkURL: track.artworkURL, artworkData: artworkData,
                isPlaying: isPlaying, duration: duration,
                elapsed: currentTime,
                updatedAt: Date().timeIntervalSince1970))
        }
        reloadWidgets()
    }

    /// Playlists + recent tracks for the shortcut widgets. Called from
    /// ContentView whenever the library changes.
    func publishLibrary(playlists: [Playlist], history: [Track]) {
        NocturneShared.writePlaylists(playlists.map { playlist in
            WidgetPlaylistSnapshot(
                id: playlist.id, name: playlist.name,
                trackCount: playlist.tracks.count,
                artworkURL: playlist.tracks.first?.artworkURL)
        })
        NocturneShared.writeRecent(history.map { track in
            WidgetTrackSnapshot(
                id: track.id, title: track.title, artist: track.artist,
                artworkURL: track.artworkURL, artworkData: nil,
                isPlaying: false, duration: track.duration ?? 0,
                elapsed: 0, updatedAt: Date().timeIntervalSince1970)
        })
        reloadWidgets()
    }

    private func reloadWidgets() {
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}
