import Foundation
import Combine
import AVFoundation
import UIKit

/// Owns everything persisted locally: imported files, playlists,
/// favourites, history and user settings. Plain JSON in Documents —
/// no account, no server, nothing leaves the phone.
final class LibraryStore: ObservableObject {
    @Published var localTracks: [Track] = []
    @Published var playlists: [Playlist] = []
    @Published var favourites: [Track] = []
    @Published var history: [Track] = []
    @Published var importMessage: String?
    @Published var downloadingTrackIDs: Set<String> = []
    @Published var downloadMessage: String?

    // Connections (YouTube sync / Spotify import). Client IDs are the
    // user's own OAuth app IDs (not secrets) in UserDefaults; tokens
    // live in the Keychain only (see Connections.swift).
    @Published var googleClientID: String = "" {
        didSet { UserDefaults.standard.set(googleClientID, forKey: "googleClientID") }
    }
    @Published var spotifyClientID: String = "" {
        didSet { UserDefaults.standard.set(spotifyClientID, forKey: "spotifyClientID") }
    }
    @Published var autoMatchYouTube: Bool = true {
        didSet { UserDefaults.standard.set(autoMatchYouTube, forKey: "autoMatchYouTube") }
    }
    @Published var googleConnected: Bool = false
    @Published var spotifyConnected: Bool = false
    @Published var pendingYouTubeSync: [PendingYouTubeSync] = []
    @Published var youtubeSyncMessage: String?
    @Published var youtubeSyncing: Bool = false

    // Settings (all features unlocked; these are just preferences).
    @Published var themeIndex: Int = 0 {
        didSet { UserDefaults.standard.set(themeIndex, forKey: "themeIndex") }
    }
    @Published var playerStyle: PlayerStyle = .bold {
        didSet { UserDefaults.standard.set(playerStyle.rawValue, forKey: "playerStyle") }
    }
    @Published var appearance: AppearanceMode = .system {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: "appearance") }
    }

    var theme: AppTheme { ThemeCatalog.theme(at: themeIndex) }

    @Published var recentSearches: [String] = []
    @Published var chartCountry: String = "in" {
        didSet { UserDefaults.standard.set(chartCountry, forKey: "chartCountry") }
    }
    @Published var homeSectionOrder: [HomeSection] = HomeSection.allCases
    @Published var hiddenHomeSections: Set<String> = []
    @Published var snowEnabled: Bool = false {
        didSet { UserDefaults.standard.set(snowEnabled, forKey: "snowEnabled") }
    }
    /// Liquid Glass design (Settings > Appearance). Default on; the
    /// LiquidGlass modifier reads the same defaults key via @AppStorage.
    @Published var liquidGlassEnabled: Bool = true {
        didSet { UserDefaults.standard.set(liquidGlassEnabled,
                                           forKey: "liquidGlassEnabled") }
    }
    /// Live Activity / Dynamic Island now-playing (default on).
    @Published var liveActivityEnabled: Bool = true {
        didSet { UserDefaults.standard.set(liveActivityEnabled,
                                           forKey: "liveActivityEnabled") }
    }
    /// Playlist to open from a widget deep link (nocturne://playlist/<id>).
    @Published var pendingDeepLinkPlaylistID: String?
    @Published var retroBodyIndex: Int = 0 {
        didSet { UserDefaults.standard.set(retroBodyIndex, forKey: "retroBodyIndex") }
    }
    @Published var retroDarkScreen: Bool = false {
        didSet { UserDefaults.standard.set(retroDarkScreen, forKey: "retroDarkScreen") }
    }
    @Published var backgroundVersion: Int = 0

    private struct PersistedState: Codable {
        var localTracks: [Track]
        var playlists: [Playlist]
        var favourites: [Track]
        var history: [Track]
        // Optional: library.json files from before YouTube sync decode
        // with nil here.
        var pendingYouTubeSync: [PendingYouTubeSync]?
    }

    static var documentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    static var musicFolderURL: URL {
        documentsURL.appendingPathComponent("Music", isDirectory: true)
    }
    static var artworkFolderURL: URL {
        documentsURL.appendingPathComponent("Artwork", isDirectory: true)
    }
    private var stateFileURL: URL {
        Self.documentsURL.appendingPathComponent("library.json")
    }

    init() {
        let defaults = UserDefaults.standard
        themeIndex = defaults.object(forKey: "themeIndex") as? Int ?? 0
        playerStyle = PlayerStyle(rawValue: defaults.string(forKey: "playerStyle") ?? "") ?? .bold
        appearance = AppearanceMode(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .system
        chartCountry = defaults.string(forKey: "chartCountry") ?? "in"
        snowEnabled = defaults.bool(forKey: "snowEnabled")
        liquidGlassEnabled = defaults.object(forKey: "liquidGlassEnabled") as? Bool ?? true
        liveActivityEnabled = defaults.object(forKey: "liveActivityEnabled") as? Bool ?? true
        retroBodyIndex = defaults.object(forKey: "retroBodyIndex") as? Int ?? 0
        retroDarkScreen = defaults.bool(forKey: "retroDarkScreen")
        recentSearches = defaults.stringArray(forKey: "recentSearches") ?? []
        googleClientID = defaults.string(forKey: "googleClientID") ?? ""
        // Your own Spotify Developer app Client ID (README has
        // the 2-minute setup). Blank until you paste yours.
        spotifyClientID = defaults.string(forKey: "spotifyClientID") ?? ""
        autoMatchYouTube = defaults.object(forKey: "autoMatchYouTube") as? Bool ?? true
        if let savedOrder = defaults.stringArray(forKey: "homeSectionOrder") {
            let mapped = savedOrder.compactMap { HomeSection(rawValue: $0) }
            let missing = HomeSection.allCases.filter { !mapped.contains($0) }
            homeSectionOrder = mapped + missing
        }
        hiddenHomeSections = Set(defaults.stringArray(forKey: "hiddenHomeSections") ?? [])
        try? FileManager.default.createDirectory(at: Self.musicFolderURL, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: Self.artworkFolderURL, withIntermediateDirectories: true)
        load()
        refreshConnectionStates()
    }

    // MARK: Persistence

    private func load() {
        guard let data = try? Data(contentsOf: stateFileURL),
              let state = try? JSONDecoder().decode(PersistedState.self, from: data) else { return }
        localTracks = state.localTracks
        playlists = state.playlists
        favourites = state.favourites
        history = state.history
        pendingYouTubeSync = state.pendingYouTubeSync ?? []
    }

    func save() {
        let state = PersistedState(localTracks: localTracks, playlists: playlists,
                                   favourites: favourites, history: history,
                                   pendingYouTubeSync: pendingYouTubeSync)
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: stateFileURL, options: .atomic)
        }
        LiveActivityManager.shared.publishLibrary(playlists: playlists,
                                                  history: history)
    }

    // MARK: Local file import

    func importFiles(_ urls: [URL]) {
        var added = 0
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let ext = url.pathExtension.isEmpty ? "m4a" : url.pathExtension
            let uniqueName = "\(UUID().uuidString).\(ext)"
            let destination = Self.musicFolderURL.appendingPathComponent(uniqueName)
            do {
                try FileManager.default.copyItem(at: url, to: destination)
            } catch {
                continue
            }
            let fallbackTitle = url.deletingPathExtension().lastPathComponent
            let track = Self.readMetadata(fileURL: destination, fileName: uniqueName,
                                          fallbackTitle: fallbackTitle)
            localTracks.append(track)
            added += 1
        }
        localTracks.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        save()
        importMessage = added > 0 ? "Imported \(added) file\(added == 1 ? "" : "s")."
                                  : "No audio files were imported."
    }

    private static func readMetadata(fileURL: URL, fileName: String, fallbackTitle: String) -> Track {
        let asset = AVURLAsset(url: fileURL)
        var title = fallbackTitle
        var artist = "Unknown Artist"
        var album = ""
        var artworkFileName: String? = nil
        for item in asset.commonMetadata {
            guard let key = item.commonKey else { continue }
            switch key {
            case .commonKeyTitle:
                if let value = item.stringValue, !value.isEmpty { title = value }
            case .commonKeyArtist:
                if let value = item.stringValue, !value.isEmpty { artist = value }
            case .commonKeyAlbumName:
                if let value = item.stringValue { album = value }
            case .commonKeyArtwork:
                if let data = item.dataValue, UIImage(data: data) != nil {
                    let name = "\(UUID().uuidString).jpg"
                    let target = artworkFolderURL.appendingPathComponent(name)
                    if (try? data.write(to: target)) != nil { artworkFileName = name }
                }
            default:
                break
            }
        }
        let seconds = CMTimeGetSeconds(asset.duration)
        return Track(id: "local-\(fileName)", title: title, artist: artist, album: album,
                     duration: seconds.isFinite && seconds > 0 ? seconds : nil,
                     artworkURL: nil, artworkFileName: artworkFileName,
                     source: .local, fileName: fileName, streamURL: nil)
    }

    func deleteLocalTrack(_ track: Track) {
        if let fileName = track.fileName {
            try? FileManager.default.removeItem(
                at: Self.musicFolderURL.appendingPathComponent(fileName))
        }
        if let artwork = track.artworkFileName {
            try? FileManager.default.removeItem(
                at: Self.artworkFolderURL.appendingPathComponent(artwork))
        }
        localTracks.removeAll { $0.id == track.id }
        save()
    }

    static func localFileURL(for track: Track) -> URL? {
        guard let fileName = track.fileName else { return nil }
        return musicFolderURL.appendingPathComponent(fileName)
    }

    static func localArtworkImage(for track: Track) -> UIImage? {
        guard let name = track.artworkFileName else { return nil }
        let url = artworkFolderURL.appendingPathComponent(name)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    // MARK: Downloads (legitimate sources only)

    /// Downloads are only for podcast episodes (published for
    /// download by their feed) and direct audio-file links the
    /// user provided/owns. Catalogue, YouTube, Spotify and Apple
    /// Music songs are never downloaded.
    func canDownload(_ track: Track) -> Bool {
        if track.source == .podcast { return track.streamURL != nil }
        return Self.directAudioURL(for: track) != nil
    }

    static func directAudioURL(for track: Track) -> URL? {
        guard let external = track.externalURL,
              let url = URL(string: external),
              let scheme = url.scheme,
              scheme == "http" || scheme == "https" else { return nil }
        let host = (url.host ?? "").lowercased()
        let blocked = ["youtube.com", "youtu.be", "spotify.com",
                       "music.apple.com", "soundcloud.com"]
        if blocked.contains(where: { host.contains($0) }) { return nil }
        let ext = url.pathExtension.lowercased()
        let audioExtensions = ["mp3", "m4a", "aac", "wav", "flac",
                               "ogg", "opus", "aiff"]
        return audioExtensions.contains(ext) ? url : nil
    }

    private static func downloadedTrackID(for track: Track) -> String {
        let safe = track.id.unicodeScalars.map { scalar -> Character in
            if CharacterSet.alphanumerics.contains(scalar)
                || scalar == "-" || scalar == "_" {
                return Character(scalar)
            }
            return "-"
        }
        return "dl-" + String(safe)
    }

    func isDownloaded(_ track: Track) -> Bool {
        let id = Self.downloadedTrackID(for: track)
        return localTracks.contains { $0.id == id }
    }

    func downloadTrack(_ track: Track) {
        guard canDownload(track), !isDownloaded(track),
              !downloadingTrackIDs.contains(track.id) else { return }
        let sourceURL: URL?
        if track.source == .podcast, let stream = track.streamURL {
            sourceURL = URL(string: stream)
        } else {
            sourceURL = Self.directAudioURL(for: track)
        }
        guard let url = sourceURL else { return }
        downloadingTrackIDs.insert(track.id)
        downloadMessage = nil
        URLSession.shared.downloadTask(with: url) { [weak self] tempURL, response, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.downloadingTrackIDs.remove(track.id)
                guard let tempURL = tempURL, error == nil else {
                    self.downloadMessage =
                        "Download failed for \(track.title). Check your connection and try again."
                    return
                }
                let ext = Self.downloadExtension(url: url, response: response)
                let fileName = Self.downloadedTrackID(for: track) + "." + ext
                let destination = Self.musicFolderURL
                    .appendingPathComponent(fileName)
                do {
                    try? FileManager.default.removeItem(at: destination)
                    try FileManager.default.moveItem(at: tempURL,
                                                     to: destination)
                } catch {
                    self.downloadMessage =
                        "Could not save \(track.title) to your library."
                    return
                }
                var downloaded = track
                downloaded.id = Self.downloadedTrackID(for: track)
                downloaded.source = .local
                downloaded.fileName = fileName
                downloaded.streamURL = nil
                self.localTracks.removeAll { $0.id == downloaded.id }
                self.localTracks.append(downloaded)
                self.localTracks.sort {
                    $0.title.localizedCaseInsensitiveCompare($1.title)
                        == .orderedAscending
                }
                self.save()
                self.downloadMessage =
                    "Downloaded \(track.title) — find it in Library, works offline and in the background."
            }
        }.resume()
    }

    private static func downloadExtension(url: URL,
                                          response: URLResponse?) -> String {
        let ext = url.pathExtension.lowercased()
        let known = ["mp3", "m4a", "aac", "wav", "flac", "ogg",
                     "opus", "aiff", "mp4"]
        if known.contains(ext) { return ext }
        if let mime = response?.mimeType?.lowercased() {
            if mime.contains("mpeg") { return "mp3" }
            if mime.contains("mp4") || mime.contains("m4a") { return "m4a" }
            if mime.contains("ogg") { return "ogg" }
            if mime.contains("wav") { return "wav" }
        }
        return "mp3"
    }

    // MARK: Favourites / history / playlists

    func isFavourite(_ track: Track) -> Bool {
        favourites.contains { $0.id == track.id }
    }

    func toggleFavourite(_ track: Track) {
        if isFavourite(track) {
            favourites.removeAll { $0.id == track.id }
        } else {
            favourites.insert(track, at: 0)
        }
        save()
    }

    func recordHistory(_ track: Track) {
        history.removeAll { $0.id == track.id }
        history.insert(track, at: 0)
        if history.count > 100 { history = Array(history.prefix(100)) }
        save()
    }

    func createPlaylist(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        playlists.append(Playlist(id: UUID().uuidString, name: trimmed, tracks: []))
        save()
    }

    func deletePlaylist(_ playlist: Playlist) {
        playlists.removeAll { $0.id == playlist.id }
        save()
    }

    func add(_ track: Track, to playlist: Playlist) {
        guard let index = playlists.firstIndex(where: { $0.id == playlist.id }) else { return }
        if !playlists[index].tracks.contains(where: { $0.id == track.id }) {
            playlists[index].tracks.append(track)
            save()
            // Manual adds to a sync-enabled linked playlist also go to
            // the matching YouTube playlist (queued first, so it works
            // offline / before connecting). Bulk imports and merges
            // deliberately do not enqueue — see Connections.swift.
            enqueueYouTubeSync(track: track, playlist: playlists[index])
        }
    }

    func remove(_ track: Track, from playlist: Playlist) {
        guard let index = playlists.firstIndex(where: { $0.id == playlist.id }) else { return }
        playlists[index].tracks.removeAll { $0.id == track.id }
        save()
    }
}
