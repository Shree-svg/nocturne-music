import Foundation
import SwiftUI
import UIKit

// MARK: - TuneMyMusic transfer bridge
//
// TuneMyMusic's public API (checked 20 Dec 2026) has one endpoint:
// POST /v2/api/share-music, which turns a song list into a share link
// anyone can open to save the playlist on their own streaming service.
// API keys come with TuneMyMusic Premium. There is no public import or
// auto-sync endpoint, so importing uses their website as a bridge:
// transfer there, export CSV/TXT, then import that file here. No
// private website endpoints are used. The optional API key lives in
// the Keychain only: never logged, never in the library backup.

enum TuneMyMusic {
    static let transferURL = URL(string: "https://www.tunemymusic.com/transfer")!
    private static let shareMusicURL =
        URL(string: "https://api.tunemymusic.com/v2/api/share-music")!
    private static let keyAccount = "tuneMyMusicAPIKey"

    // MARK: API key (Keychain only)

    static var hasAPIKey: Bool {
        !(KeychainStore.get(account: keyAccount) ?? "").isEmpty
    }

    static func saveAPIKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        KeychainStore.set(trimmed.isEmpty ? nil : trimmed, account: keyAccount)
    }

    static func removeAPIKey() {
        KeychainStore.set(nil, account: keyAccount)
    }

    // MARK: CSV / tracklist export (free, no key needed)

    private static func csvField(_ value: String) -> String {
        if value.contains(",") || value.contains("\"")
            || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    private static func csvRow(playlistName: String, track: Track) -> String {
        let videoID = track.youtubeVideoID ?? ""
        let youtubeURL = videoID.isEmpty
            ? "" : "https://music.youtube.com/watch?v=\(videoID)"
        let fields = [playlistName, track.title, track.artist, videoID,
                      youtubeURL, track.artworkURL ?? "", track.source.rawValue]
        return fields.map(csvField).joined(separator: ",")
    }

    static func csv(for playlists: [Playlist]) -> String {
        var lines = ["playlist,title,artist,video_id,youtube_url,artwork_url,type"]
        for playlist in playlists {
            for track in playlist.tracks {
                lines.append(csvRow(playlistName: playlist.name, track: track))
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func tracklistText(for playlist: Playlist) -> String {
        playlist.tracks.map { track in
            track.artist.isEmpty ? track.title : "\(track.artist) - \(track.title)"
        }.joined(separator: "\n")
    }

    private static func safeFileName(_ name: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = name.unicodeScalars.map {
            allowed.contains($0) ? Character($0) : "-"
        }
        let result = String(cleaned).trimmingCharacters(
            in: CharacterSet(charactersIn: "-"))
        return result.isEmpty ? "playlist" : result
    }

    /// Writes the CSV to a temporary file for the share sheet.
    static func csvFileURL(for playlists: [Playlist], fileName: String) -> URL {
        let target = FileManager.default.temporaryDirectory
            .appendingPathComponent(safeFileName(fileName) + ".csv")
        try? csv(for: playlists).write(to: target, atomically: true,
                                       encoding: .utf8)
        return target
    }

    // MARK: Share link (official API, Premium key)

    private struct ShareRequest: Encodable {
        struct PlaylistPayload: Encodable {
            var playlist_name: String
            var tracks: [TrackPayload]
        }
        struct TrackPayload: Encodable {
            var name: String
            var artist: String
        }
        var playlists: [PlaylistPayload]
    }

    private struct ShareResponse: Decodable {
        struct Payload: Decodable {
            var shareLink: String?
            var shareId: String?
        }
        var success: Bool?
        var data: Payload?
    }

    enum ShareError: LocalizedError {
        case noKey
        case emptyPlaylist
        case premiumKeyRejected
        case rateLimited
        case offline
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .noKey:
                return "Share links need a TuneMyMusic Premium API key. Add yours in Settings > Connections, or use the free Export CSV / Copy tracklist route instead."
            case .emptyPlaylist:
                return "This playlist is empty, so there is nothing to share yet."
            case .premiumKeyRejected:
                return "TuneMyMusic rejected the API key. Keys are included with TuneMyMusic Premium — check the key in Settings > Connections, or use the free CSV export."
            case .rateLimited:
                return "TuneMyMusic is rate-limiting requests right now. Wait a bit and try again, or use the free CSV export."
            case .offline:
                return "No connection. Check your internet and try again — CSV export and Copy tracklist work offline."
            case .failed(let detail):
                return detail
            }
        }
    }

    /// Creates a TuneMyMusic share link for one playlist through the
    /// official share-music endpoint. Sends title/artist only.
    static func createShareLink(for playlist: Playlist) async throws -> URL {
        guard let key = KeychainStore.get(account: keyAccount),
              !key.isEmpty else { throw ShareError.noKey }
        let tracks = playlist.tracks.filter {
            !$0.title.trimmingCharacters(in: .whitespaces).isEmpty
        }
        guard !tracks.isEmpty else { throw ShareError.emptyPlaylist }

        let payload = ShareRequest(playlists: [
            ShareRequest.PlaylistPayload(
                playlist_name: playlist.name,
                tracks: tracks.map {
                    ShareRequest.TrackPayload(name: $0.title, artist: $0.artist)
                })
        ])
        var request = URLRequest(url: shareMusicURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError
            where error.code == .notConnectedToInternet
                || error.code == .networkConnectionLost
                || error.code == .timedOut {
            throw ShareError.offline
        }
        if let http = response as? HTTPURLResponse {
            switch http.statusCode {
            case 200...299:
                break
            case 401, 403:
                throw ShareError.premiumKeyRejected
            case 429:
                throw ShareError.rateLimited
            default:
                throw ShareError.failed(
                    "TuneMyMusic could not create the link (HTTP \(http.statusCode)). The free CSV export still works.")
            }
        }
        guard let decoded = try? JSONDecoder().decode(ShareResponse.self,
                                                      from: data),
              decoded.success != false,
              let link = decoded.data?.shareLink,
              let url = URL(string: link) else {
            throw ShareError.failed(
                "TuneMyMusic replied without a share link. Try again, or use the free CSV export.")
        }
        return url
    }
}

// MARK: - Per-playlist actions (Library sheet + playlist detail)

struct TuneMyMusicPlaylistActions: View {
    var playlist: Playlist
    @Environment(\.openURL) private var openURL
    @State private var busy = false
    @State private var message: String?
    @State private var shareLink: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 16) {
                ShareLink(item: TuneMyMusic.csvFileURL(
                    for: [playlist], fileName: playlist.name)) {
                    Label("Export CSV", systemImage: "doc.text")
                }
                Button {
                    UIPasteboard.general.string =
                        TuneMyMusic.tracklistText(for: playlist)
                    message = "Tracklist copied — paste it into TuneMyMusic's free-text transfer."
                } label: {
                    Label("Copy tracklist", systemImage: "doc.on.doc")
                }
            }
            .font(.subheadline)
            HStack(spacing: 16) {
                Button {
                    openURL(TuneMyMusic.transferURL)
                } label: {
                    Label("Open TuneMyMusic", systemImage: "arrow.up.forward.app")
                }
                Button {
                    Task { await makeShareLink() }
                } label: {
                    Label(busy ? "Creating link…" : "Create share link",
                          systemImage: "link")
                }
                .disabled(busy || playlist.tracks.isEmpty)
            }
            .font(.subheadline)
            if let shareLink = shareLink {
                Text(shareLink.absoluteString)
                    .font(.caption).foregroundColor(.secondary)
                    .textSelection(.enabled)
                HStack(spacing: 16) {
                    Button("Copy link") {
                        UIPasteboard.general.string = shareLink.absoluteString
                        message = "Share link copied."
                    }
                    Button("Open link") { openURL(shareLink) }
                    ShareLink(item: shareLink) {
                        Label("Share link", systemImage: "square.and.arrow.up")
                    }
                }
                .font(.subheadline)
            }
            if let message = message {
                Text(message).font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func makeShareLink() async {
        busy = true
        message = nil
        do {
            shareLink = try await TuneMyMusic.createShareLink(for: playlist)
            message = "Anyone opening this link can save the playlist to their own streaming service."
        } catch {
            message = error.localizedDescription
        }
        busy = false
    }
}

/// TuneMyMusic section inside a playlist's detail screen.
struct PlaylistTuneMyMusicSection: View {
    var playlistID: String
    @EnvironmentObject private var store: LibraryStore

    var body: some View {
        if let playlist = store.playlists.first(where: { $0.id == playlistID }) {
            Section("TuneMyMusic") {
                TuneMyMusicPlaylistActions(playlist: playlist)
                Text("Export CSV or copy the tracklist free, then upload/paste it on TuneMyMusic to rebuild this playlist on Spotify, Apple Music, YouTube Music and more. Share links need a TuneMyMusic Premium API key (Settings > Connections).")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
    }
}

// MARK: - Library sheet

struct TuneMyMusicView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            List {
                Section("Bring music in (import bridge)") {
                    Text("TuneMyMusic has no import API, so use their website as the bridge — free for up to 500 tracks:")
                        .font(.subheadline)
                    Text("1. Open TuneMyMusic and transfer from Spotify, Apple Music, YouTube Music or another service.\n2. Export the result as CSV or TXT.\n3. Back here, use Library > Import Apollo Backup (CSV / JSON / ZIP) or Import Playlist (CSV / Paste) and pick that file.")
                        .font(.subheadline).foregroundColor(.secondary)
                    Button {
                        openURL(TuneMyMusic.transferURL)
                    } label: {
                        Label("Open TuneMyMusic transfer",
                              systemImage: "arrow.up.forward.app")
                            .foregroundColor(.primary)
                    }
                }

                Section("Send music out (export / share)") {
                    if store.playlists.isEmpty {
                        Text("No playlists yet. Import or create one, then export it here.")
                            .font(.subheadline).foregroundColor(.secondary)
                    } else {
                        ShareLink(item: TuneMyMusic.csvFileURL(
                            for: store.playlists,
                            fileName: "NocturneMusic-Playlists")) {
                            Label("Export all playlists as CSV",
                                  systemImage: "doc.text")
                        }
                        Text("Upload the CSV on TuneMyMusic to rebuild your playlists on another service. Per playlist below: CSV export and Copy tracklist are free; Create share link uses the official TuneMyMusic API and needs a Premium API key (Settings > Connections).")
                            .font(.caption).foregroundColor(.secondary)
                    }
                }

                ForEach(store.playlists) { playlist in
                    Section("\(playlist.name) — \(playlist.tracks.count) tracks") {
                        TuneMyMusicPlaylistActions(playlist: playlist)
                    }
                }
            }
            .navigationTitle("TuneMyMusic")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Done") { dismiss() }
            }
        }
    }
}

// MARK: - Settings > Connections

struct TuneMyMusicSettingsSection: View {
    @State private var keyInput = ""
    @State private var hasKey = false
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("TuneMyMusic share links", systemImage: "arrow.left.arrow.right")
                .font(.headline)
            Text(hasKey ? "API key saved" : "No API key saved")
                .font(.caption)
                .foregroundColor(hasKey ? .green : .secondary)
            SecureField("TuneMyMusic API key", text: $keyInput)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.caption)
            Text("Optional. CSV export and Copy tracklist in Library > Transfer with TuneMyMusic are free. A share link (anyone can save your playlist to their service) uses TuneMyMusic's official API, and API keys are included with TuneMyMusic Premium. The key is stored in the Keychain only — never in backups. TuneMyMusic has no import/auto-sync API, so importing still goes through their website + CSV.")
                .font(.caption).foregroundColor(.secondary)
            HStack(spacing: 16) {
                Button("Save API Key") {
                    TuneMyMusic.saveAPIKey(keyInput)
                    keyInput = ""
                    hasKey = TuneMyMusic.hasAPIKey
                    message = hasKey ? "API key saved in the Keychain."
                                     : "Enter a key first."
                }
                .disabled(keyInput.trimmingCharacters(
                    in: .whitespacesAndNewlines).isEmpty)
                if hasKey {
                    Button("Remove Key", role: .destructive) {
                        TuneMyMusic.removeAPIKey()
                        hasKey = false
                        message = "API key removed."
                    }
                }
            }
            if let message = message {
                Text(message).font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 4)
        .onAppear { hasKey = TuneMyMusic.hasAPIKey }
    }
}
