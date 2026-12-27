import Foundation
import SwiftUI
import UIKit
import Compression

// MARK: - Apollo backup import types

/// One playlist detected in an Apollo backup (CSV or backup.json).
struct ApolloImportGroup: Identifiable {
    var id = UUID()
    var name: String
    var youtubePlaylistID: String? = nil
    var tracks: [Track]
}

/// Everything detected in the picked file(s), shown for confirmation
/// before anything is added to the library.
struct ApolloImportPreview: Identifiable {
    var id = UUID()
    var fileNames: [String] = []
    var groups: [ApolloImportGroup] = []
    var favouriteTracks: [Track] = []
    var historyTracks: [Track] = []
    var emptyPlaylistNames: [String] = []
    var skippedRows: Int = 0
    var applyDarkTheme: Bool = false
    var themeIndex: Int? = nil
    var enableShuffle: Bool = false

    var totalTracks: Int { groups.reduce(0) { $0 + $1.tracks.count } }
    var isEmpty: Bool {
        groups.isEmpty && favouriteTracks.isEmpty && historyTracks.isEmpty
    }

    mutating func merge(_ other: ApolloImportPreview) {
        fileNames.append(contentsOf: other.fileNames)
        for group in other.groups {
            if let index = groups.firstIndex(where: {
                LibraryStore.normalisedName($0.name) == LibraryStore.normalisedName(group.name)
            }) {
                groups[index].tracks.append(contentsOf: group.tracks)
                if groups[index].youtubePlaylistID == nil {
                    groups[index].youtubePlaylistID = group.youtubePlaylistID
                }
            } else {
                groups.append(group)
            }
        }
        favouriteTracks.append(contentsOf: other.favouriteTracks)
        historyTracks.append(contentsOf: other.historyTracks)
        emptyPlaylistNames.append(contentsOf: other.emptyPlaylistNames)
        skippedRows += other.skippedRows
        applyDarkTheme = applyDarkTheme || other.applyDarkTheme
        if themeIndex == nil { themeIndex = other.themeIndex }
        enableShuffle = enableShuffle || other.enableShuffle
    }
}

// Tolerant decoding of Apollo's backup.json (unknown keys ignored).
private struct ApolloBackupFile: Decodable {
    var version: Int?
    var playlists: [ApolloBackupPlaylist]?
    var history: [ApolloBackupSong]?
    var settings: ApolloBackupSettings?
}

private struct ApolloBackupPlaylist: Decodable {
    var id: String?
    var name: String?
    var source: String?
    var songs: [ApolloBackupSong]?
    var isPinned: Bool?
    var externalId: String?
    var externalType: String?
}

private struct ApolloBackupSong: Decodable {
    var id: String?
    var title: String?
    var subtitle: String?
    var imageUrl: String?
    var image: String?
    var type: String?
}

private struct ApolloBackupSettings: Decodable {
    var themeMode: String?
    var primaryColorIndex: Int?
    var shuffleMode: String?

    enum CodingKeys: String, CodingKey {
        case themeMode = "theme_mode"
        case primaryColorIndex = "primary_color_index"
        case shuffleMode = "shuffle_mode"
    }
}

extension LibraryStore {
    // MARK: Recent searches
    func recordSearch(_ term: String) {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        recentSearches.removeAll { $0.lowercased() == trimmed.lowercased() }
        recentSearches.insert(trimmed, at: 0)
        if recentSearches.count > 12 { recentSearches = Array(recentSearches.prefix(12)) }
        UserDefaults.standard.set(recentSearches, forKey: "recentSearches")
    }

    func clearRecentSearches() {
        recentSearches = []
        UserDefaults.standard.removeObject(forKey: "recentSearches")
    }

    // MARK: Home layout
    func saveHomeLayout() {
        UserDefaults.standard.set(homeSectionOrder.map { $0.rawValue },
                                  forKey: "homeSectionOrder")
        UserDefaults.standard.set(Array(hiddenHomeSections),
                                  forKey: "hiddenHomeSections")
    }

    func moveHomeSection(fromOffsets: IndexSet, toOffset: Int) {
        homeSectionOrder.move(fromOffsets: fromOffsets, toOffset: toOffset)
        saveHomeLayout()
    }

    func setHomeSection(_ section: HomeSection, visible: Bool) {
        if visible {
            hiddenHomeSections.remove(section.rawValue)
        } else {
            hiddenHomeSections.insert(section.rawValue)
        }
        saveHomeLayout()
    }

    // MARK: Playlist operations
    func sortPlaylist(_ playlist: Playlist, byArtist: Bool) {
        guard let index = playlists.firstIndex(where: { $0.id == playlist.id }) else { return }
        playlists[index].tracks.sort {
            let a = byArtist ? $0.artist : $0.title
            let b = byArtist ? $1.artist : $1.title
            return a.localizedCaseInsensitiveCompare(b) == .orderedAscending
        }
        save()
    }

    func moveTracks(in playlist: Playlist, fromOffsets: IndexSet, toOffset: Int) {
        guard let index = playlists.firstIndex(where: { $0.id == playlist.id }) else { return }
        playlists[index].tracks.move(fromOffsets: fromOffsets, toOffset: toOffset)
        save()
    }

    /// Merges source into target (duplicates skipped). Source is kept.
    func mergePlaylist(_ source: Playlist, into target: Playlist) {
        guard source.id != target.id,
              let targetIndex = playlists.firstIndex(where: { $0.id == target.id }) else { return }
        let existing = Set(playlists[targetIndex].tracks.map { $0.id })
        for track in source.tracks where !existing.contains(track.id) {
            playlists[targetIndex].tracks.append(track)
        }
        save()
    }

    func sortLocalTracks(byArtist: Bool) {
        localTracks.sort {
            let a = byArtist ? $0.artist : $0.title
            let b = byArtist ? $1.artist : $1.title
            return a.localizedCaseInsensitiveCompare(b) == .orderedAscending
        }
        save()
    }

    // MARK: Apollo backup import (CSV + backup.json, metadata/linking only)

    static func normalisedName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Dedupe key: YouTube video ID when known, else normalised title+artist.
    static func importKey(for track: Track) -> String {
        if let external = track.externalURL, let videoID = youtubeVideoID(from: external) {
            return "yt:" + videoID
        }
        return normalisedText(track.title) + "|" + normalisedText(track.artist)
    }

    private static func normalisedText(_ text: String) -> String {
        let parts = text.lowercased().components(
            separatedBy: CharacterSet.alphanumerics.inverted)
        return parts.filter { !$0.isEmpty }.joined(separator: " ")
    }

    static func isYouTubeVideoID(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 11 else { return false }
        let allowed = CharacterSet(charactersIn:
            "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")
        return trimmed.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    static func youtubeVideoID(from urlString: String) -> String? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        if isYouTubeVideoID(trimmed) { return trimmed }
        guard let components = URLComponents(string: trimmed) else { return nil }
        if let host = components.host, host.contains("youtu.be") {
            let candidate = components.path.trimmingCharacters(
                in: CharacterSet(charactersIn: "/"))
            return isYouTubeVideoID(candidate) ? candidate : nil
        }
        if let items = components.queryItems {
            for item in items where item.name == "v" {
                if let value = item.value, isYouTubeVideoID(value) { return value }
            }
        }
        return nil
    }

    /// "Song • Anuv Jain" / "Video • Channel" -> "Anuv Jain" / "Channel".
    static func cleanedArtist(_ raw: String) -> String {
        var artist = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["Song • ", "Video • ", "Song - ", "Video - "] {
            if artist.hasPrefix(prefix) {
                artist = String(artist.dropFirst(prefix.count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }
        return artist
    }

    private static func cleanedTitle(_ raw: String) -> String {
        var title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = title.range(of: "^[0-9]+[.)]\\s+", options: .regularExpression) {
            title = String(title[range.upperBound...])
        }
        return title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func cleanedPlaylistName(fromFileName fileName: String) -> String {
        var name = (fileName as NSString).deletingPathExtension
        name = name.replacingOccurrences(of: "_", with: " ")
                   .replacingOccurrences(of: "-", with: " ")
        let parts = name.split(separator: " ").map(String.init)
        name = parts.joined(separator: " ")
        if name.isEmpty { return "Imported Playlist" }
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// UTF-8, then UTF-16 (BOM or NUL-pattern sniff), then Latin-1.
    static func decodeImportText(_ data: Data) -> String? {
        if data.count >= 3, data[0] == 0xEF, data[1] == 0xBB, data[2] == 0xBF {
            return String(data: data.dropFirst(3), encoding: .utf8)
        }
        if data.count >= 2, data[0] == 0xFF, data[1] == 0xFE {
            return String(data: data, encoding: .utf16LittleEndian)
        }
        if data.count >= 2, data[0] == 0xFE, data[1] == 0xFF {
            return String(data: data, encoding: .utf16BigEndian)
        }
        if let utf8 = String(data: data, encoding: .utf8) { return utf8 }
        // UTF-16 without BOM: ASCII text has a NUL in every other byte.
        let sample = Array(data.prefix(200))
        if sample.count >= 4 {
            var evenZeros = 0
            var oddZeros = 0
            for (index, byte) in sample.enumerated() where byte == 0 {
                if index % 2 == 0 { evenZeros += 1 } else { oddZeros += 1 }
            }
            if oddZeros > sample.count / 8 {
                return String(data: data, encoding: .utf16LittleEndian)
            }
            if evenZeros > sample.count / 8 {
                return String(data: data, encoding: .utf16BigEndian)
            }
        }
        return String(data: data, encoding: .isoLatin1)
    }

    // MARK: CSV tokenising

    /// Proper CSV rows: quoted fields may contain the delimiter, newlines
    /// and escaped double-quotes (""). Handles CRLF and a leading BOM.
    private static func tokeniseCSV(_ text: String, delimiter: Character) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        let characters = Array(text)
        var index = 0
        if let first = characters.first, first == "\u{FEFF}" { index = 1 }
        while index < characters.count {
            let character = characters[index]
            if inQuotes {
                if character == "\"" {
                    if index + 1 < characters.count, characters[index + 1] == "\"" {
                        field.append("\"")
                        index += 2
                        continue
                    }
                    inQuotes = false
                    index += 1
                    continue
                }
                field.append(character)
                index += 1
                continue
            }
            if character == "\"", field.isEmpty {
                inQuotes = true
                index += 1
                continue
            }
            if character == delimiter {
                row.append(field.trimmingCharacters(in: .whitespaces))
                field = ""
                index += 1
                continue
            }
            if character == "\n" || character == "\r" || character == "\r\n" {
                row.append(field.trimmingCharacters(in: .whitespaces))
                field = ""
                rows.append(row)
                row = []
                index += 1
                continue
            }
            field.append(character)
            index += 1
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field.trimmingCharacters(in: .whitespaces))
            rows.append(row)
        }
        return rows
    }

    private static func normalisedHeader(_ cell: String) -> String {
        cell.lowercased().components(
            separatedBy: CharacterSet.alphanumerics.inverted).joined()
    }

    /// Maps normalised header names to field names.
    private static let headerSynonyms: [String: String] = [
        "title": "title", "track": "title", "song": "title", "name": "title",
        "videotitle": "title", "trackname": "title", "songname": "title",
        "tracktitle": "title",
        "artist": "artist", "artistname": "artist", "artists": "artist",
        "channel": "artist", "channelname": "artist", "uploader": "artist",
        "creator": "artist", "singer": "artist", "subtitle": "artist",
        "album": "album", "albumname": "album",
        "duration": "duration", "length": "duration", "time": "duration",
        "durationseconds": "duration", "durationsec": "duration",
        "seconds": "duration", "tracklength": "duration",
        "durationms": "durationMs", "durationmillis": "durationMs",
        "durationmilliseconds": "durationMs",
        "artwork": "artwork", "thumbnail": "artwork", "image": "artwork",
        "cover": "artwork", "artworkurl": "artwork", "thumbnailurl": "artwork",
        "imageurl": "artwork", "coverurl": "artwork", "art": "artwork",
        "poster": "artwork",
        "playlist": "playlist", "playlistname": "playlist", "list": "playlist",
        "collection": "playlist", "playlisttitle": "playlist",
        "liked": "liked", "favourite": "liked", "favorite": "liked",
        "isliked": "liked", "isfavourite": "liked", "isfavorite": "liked",
        "like": "liked", "fav": "liked",
        "url": "url", "link": "url", "youtubeurl": "url", "videourl": "url",
        "youtubelink": "url", "watchurl": "url", "href": "url",
        "permalink": "url",
        "videoid": "videoID", "youtubeid": "videoID", "id": "videoID",
        "youtubevideoid": "videoID", "ytid": "videoID",
        "position": "position", "index": "position",
        "tracknumber": "position", "order": "position", "number": "position",
        "no": "position",
    ]

    private static func headerMap(for row: [String]) -> [String: Int] {
        var map: [String: Int] = [:]
        for (index, cell) in row.enumerated() {
            if let field = headerSynonyms[normalisedHeader(cell)], map[field] == nil {
                map[field] = index
            }
        }
        return map
    }

    private static func isHeaderRow(_ row: [String]) -> Bool {
        let map = headerMap(for: row)
        return map["title"] != nil || (map["artist"] != nil && map.count >= 2)
            || (map["url"] != nil && map.count >= 2)
    }

    /// Picks comma / semicolon / tab by header matches, then column shape.
    private static func detectDelimiter(_ text: String) -> Character {
        var best: Character = ","
        var bestScore = -1
        for delimiter in [Character(","), Character(";"), Character("\t")] {
            let rows = tokeniseCSV(text, delimiter: delimiter)
                .filter { !$0.allSatisfy { $0.isEmpty } }
            guard let first = rows.first else { continue }
            let headerScore = isHeaderRow(first) ? headerMap(for: first).count * 100 : 0
            let multiColumn = rows.prefix(20).filter { $0.count > 1 }.count
            let score = headerScore + multiColumn
            if score > bestScore {
                bestScore = score
                best = delimiter
            }
        }
        return best
    }

    private static func parseDuration(_ raw: String, milliseconds: Bool) -> Double? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for suffix in ["seconds", "second", "secs", "sec", "s"] {
            if value.hasSuffix(suffix) {
                value = String(value.dropLast(suffix.count))
                    .trimmingCharacters(in: .whitespaces)
                break
            }
        }
        if value.isEmpty { return nil }
        if value.contains(":") {
            let parts = value.split(separator: ":").map(String.init)
            var total = 0.0
            for part in parts {
                guard let number = Double(part) else { return nil }
                total = total * 60 + number
            }
            return total > 0 ? total : nil
        }
        guard let number = Double(value), number > 0 else { return nil }
        return milliseconds ? number / 1000 : number
    }

    private static func parseLiked(_ raw: String) -> Bool {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ["true", "yes", "y", "1", "✓", "★", "liked", "favourite",
                "favorite", "fav"].contains(value)
    }

    private static func validWebURL(_ raw: String) -> String? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("//") { value = "https:" + value }
        guard value.hasPrefix("http://") || value.hasPrefix("https://"),
              URL(string: value) != nil else { return nil }
        return value
    }

    /// Parses an Apollo CSV export (or any similar CSV) into a preview.
    /// Columns recognised: playlist, title, artist, album, duration,
    /// artwork/thumbnail, liked/favourite, url, video_id (plus synonyms).
    static func parseApolloCSV(text: String, fallbackPlaylistName: String)
        -> ApolloImportPreview {
        var preview = ApolloImportPreview()
        let delimiter = detectDelimiter(text)
        let rows = tokeniseCSV(text, delimiter: delimiter)
        guard let firstDataIndex = rows.firstIndex(where: {
            !$0.allSatisfy { $0.isEmpty }
        }) else { return preview }

        let firstRow = rows[firstDataIndex]
        let hasHeader = isHeaderRow(firstRow)
        let columns = hasHeader ? headerMap(for: firstRow) : [:]
        let startIndex = hasHeader ? firstDataIndex + 1 : firstDataIndex

        func cell(_ row: [String], _ field: String) -> String {
            guard let index = columns[field], index < row.count else { return "" }
            return row[index]
        }

        struct Pending {
            var playlistName: String
            var track: Track
            var liked: Bool
            var position: Double?
            var order: Int
        }
        var pending: [Pending] = []
        var order = 0

        for row in rows[startIndex...] {
            order += 1
            if row.allSatisfy({ $0.isEmpty }) { continue }
            // Repeated header rows inside the file.
            if hasHeader, isHeaderRow(row),
               normalisedHeader(row.first ?? "") == normalisedHeader(firstRow.first ?? "") {
                preview.skippedRows += 1
                continue
            }

            var title = ""
            var artist = ""
            var album = ""
            var duration: Double? = nil
            var artwork: String? = nil
            var playlistName = fallbackPlaylistName
            var liked = false
            var externalURL: String? = nil
            var position: Double? = nil

            if hasHeader {
                title = cell(row, "title")
                artist = cell(row, "artist")
                album = cell(row, "album")
                if !cell(row, "duration").isEmpty {
                    duration = parseDuration(cell(row, "duration"), milliseconds: false)
                } else if !cell(row, "durationMs").isEmpty {
                    duration = parseDuration(cell(row, "durationMs"), milliseconds: true)
                }
                artwork = validWebURL(cell(row, "artwork"))
                let playlistCell = cell(row, "playlist")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !playlistCell.isEmpty { playlistName = playlistCell }
                liked = parseLiked(cell(row, "liked"))
                externalURL = validWebURL(cell(row, "url"))
                let videoIDCell = cell(row, "videoID")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if externalURL == nil, isYouTubeVideoID(videoIDCell) {
                    externalURL = "https://music.youtube.com/watch?v=\(videoIDCell)"
                }
                position = Double(cell(row, "position"))
            } else if row.count == 1 {
                let line = row[0]
                if line.lowercased().hasPrefix("http") {
                    preview.skippedRows += 1
                    continue
                }
                if line.contains(" - ") {
                    let parts = line.split(separator: "-", maxSplits: 1).map {
                        String($0).trimmingCharacters(in: .whitespaces)
                    }
                    if parts.count == 2 { artist = parts[0]; title = parts[1] }
                } else {
                    title = line
                }
            } else if row.count == 2, row[1].contains(" - "),
                      !row[0].contains(" - ") {
                // "Lady Gaga, Bruno Mars - Die With A Smile" pasted as text:
                // the comma belongs to the artist, not the CSV.
                let parts = row[1].split(separator: "-", maxSplits: 1).map {
                    String($0).trimmingCharacters(in: .whitespaces)
                }
                if parts.count == 2 {
                    artist = row[0] + ", " + parts[0]
                    title = parts[1]
                }
            } else {
                title = row[0]
                artist = row.count > 1 ? row[1] : ""
                album = row.count > 2 ? row[2] : ""
                if row.count > 3 {
                    duration = parseDuration(row[3], milliseconds: false)
                }
            }

            title = cleanedTitle(title)
            artist = cleanedArtist(artist)
            if artist.isEmpty, title.contains(" - ") {
                let parts = title.split(separator: "-", maxSplits: 1).map {
                    String($0).trimmingCharacters(in: .whitespaces)
                }
                if parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty {
                    artist = parts[0]
                    title = parts[1]
                }
            }
            let lowerTitle = title.lowercased()
            if title.isEmpty || lowerTitle.hasPrefix("http")
                || ["title", "track", "song", "name"].contains(lowerTitle) {
                preview.skippedRows += 1
                continue
            }

            let track = Track(id: "apollo-\(UUID().uuidString)",
                              title: title, artist: artist, album: album,
                              duration: duration, artworkURL: artwork,
                              artworkFileName: nil, source: .metadata,
                              fileName: nil, streamURL: nil,
                              externalURL: externalURL)
            pending.append(Pending(playlistName: playlistName, track: track,
                                   liked: liked, position: position, order: order))
        }

        // Group by playlist, preserving first-appearance order; sort each
        // group by its position column when one was provided.
        var groupOrder: [String] = []
        var grouped: [String: [Pending]] = [:]
        for item in pending {
            let key = normalisedName(item.playlistName)
            if grouped[key] == nil { groupOrder.append(key) }
            grouped[key, default: []].append(item)
        }
        for key in groupOrder {
            let items = (grouped[key] ?? []).sorted { a, b in
                let aPos = a.position ?? Double(a.order)
                let bPos = b.position ?? Double(b.order)
                return aPos != bPos ? aPos < bPos : a.order < b.order
            }
            guard let first = items.first else { continue }
            let name = first.playlistName
            let lower = normalisedName(name)
            if lower == "history" {
                preview.historyTracks.append(contentsOf: items.map { $0.track })
                continue
            }
            preview.groups.append(ApolloImportGroup(name: name,
                                                    tracks: items.map { $0.track }))
            let isFavouritesList = ["liked", "favourite", "favourites",
                                    "favorite", "favorites"].contains(lower)
            for item in items where item.liked || isFavouritesList {
                preview.favouriteTracks.append(item.track)
            }
        }
        return preview
    }

    // MARK: Apollo backup.json

    private static func track(fromApolloSong song: ApolloBackupSong) -> Track? {
        let title = cleanedTitle(song.title ?? "")
        guard !title.isEmpty else { return nil }
        let artist = cleanedArtist(song.subtitle ?? "")
        var externalURL: String? = nil
        var trackID = "apollo-\(UUID().uuidString)"
        if let songID = song.id, isYouTubeVideoID(songID) {
            externalURL = "https://music.youtube.com/watch?v=\(songID)"
            trackID = "yt-\(songID)"
        }
        return Track(id: trackID, title: title, artist: artist, album: "",
                     duration: nil,
                     artworkURL: validWebURL(song.imageUrl ?? song.image ?? ""),
                     artworkFileName: nil, source: .metadata,
                     fileName: nil, streamURL: nil, externalURL: externalURL)
    }

    static func parseApolloJSON(data: Data, fileName: String) -> ApolloImportPreview? {
        guard let backup = try? JSONDecoder().decode(ApolloBackupFile.self, from: data),
              backup.playlists != nil || backup.history != nil else {
            return nil
        }
        var preview = ApolloImportPreview()
        preview.fileNames = [fileName]
        for playlist in backup.playlists ?? [] {
            let name = (playlist.name ?? "").trimmingCharacters(
                in: .whitespacesAndNewlines)
            let tracks = (playlist.songs ?? []).compactMap { track(fromApolloSong: $0) }
            let lower = normalisedName(name)
            let isFavourites = playlist.source == "favorite"
                || ["favorite", "favourite", "favorites", "favourites", "liked"]
                    .contains(lower)
            if tracks.isEmpty {
                if !name.isEmpty { preview.emptyPlaylistNames.append(name) }
                continue
            }
            if isFavourites {
                preview.favouriteTracks.append(contentsOf: tracks)
                preview.groups.append(ApolloImportGroup(
                    name: name.isEmpty ? "Favourites" : name, tracks: tracks))
            } else {
                preview.groups.append(ApolloImportGroup(
                    name: name.isEmpty ? "Imported Playlist" : name,
                    youtubePlaylistID: playlist.externalId.flatMap {
                        isYouTubePlaylistID($0) ? $0 : nil
                    },
                    tracks: tracks))
            }
        }
        preview.historyTracks = (backup.history ?? [])
            .compactMap { track(fromApolloSong: $0) }
        if let settings = backup.settings {
            preview.applyDarkTheme = settings.themeMode == "dark"
            preview.themeIndex = settings.primaryColorIndex
            preview.enableShuffle = settings.shuffleMode == "shuffle"
        }
        return preview
    }

    // MARK: Reading picked files (CSV / JSON / ZIP)

    /// Builds a preview from picked files. Accepts Apollo's backup.json,
    /// CSV exports, plain-text tracklists, and the .zip Apollo shares
    /// (backup.json / CSVs are extracted from it on-device).
    func makeApolloPreview(urls: [URL]) -> ApolloImportPreview? {
        var combined = ApolloImportPreview()
        var foundAnything = false
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { continue }
            let ext = url.pathExtension.lowercased()
            if ext == "zip" {
                for entry in Self.extractZipEntries(data)
                where ["json", "csv", "txt", "tsv"].contains(entry.name
                        .split(separator: ".").last.map(String.init)?.lowercased() ?? "") {
                    if let preview = Self.preview(from: entry.data, fileName: entry.name) {
                        combined.merge(preview)
                        foundAnything = true
                    }
                }
            } else if let preview = Self.preview(from: data, fileName: url.lastPathComponent) {
                combined.merge(preview)
                foundAnything = true
            }
        }
        return foundAnything && !combined.isEmpty ? combined : nil
    }

    private static func preview(from data: Data, fileName: String) -> ApolloImportPreview? {
        let ext = (fileName as NSString).pathExtension.lowercased()
        if ext == "json" {
            return parseApolloJSON(data: data, fileName: fileName)
        }
        guard let text = decodeImportText(data) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{"),
           let jsonPreview = parseApolloJSON(data: data, fileName: fileName) {
            return jsonPreview
        }
        var preview = parseApolloCSV(
            text: text,
            fallbackPlaylistName: cleanedPlaylistName(fromFileName: fileName))
        preview.fileNames = [fileName]
        return preview.isEmpty ? nil : preview
    }

    /// Minimal, bounded ZIP reader for Apollo's backup .zip: walks local
    /// file headers and inflates stored/deflate entries with the system
    /// Compression framework. Anything unexpected is skipped, never
    /// trusted — entry count and sizes are capped.
    private static func extractZipEntries(_ data: Data) -> [(name: String, data: Data)] {
        let bytes = [UInt8](data)
        func read16(_ offset: Int) -> Int? {
            guard offset + 1 < bytes.count else { return nil }
            return Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
        }
        func read32(_ offset: Int) -> Int? {
            guard offset + 3 < bytes.count else { return nil }
            return Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
                | (Int(bytes[offset + 2]) << 16) | (Int(bytes[offset + 3]) << 24)
        }
        var entries: [(name: String, data: Data)] = []
        var offset = 0
        while entries.count < 50,
              let signature = read32(offset), signature == 0x04034b50,
              let flags = read16(offset + 6),
              let method = read16(offset + 8),
              let compressedSize = read32(offset + 18),
              let uncompressedSize = read32(offset + 22),
              let nameLength = read16(offset + 26),
              let extraLength = read16(offset + 28) {
            let nameStart = offset + 30
            let dataStart = nameStart + nameLength + extraLength
            let dataEnd = dataStart + compressedSize
            guard nameStart + nameLength <= bytes.count,
                  dataEnd <= bytes.count, compressedSize >= 0,
                  uncompressedSize >= 0, uncompressedSize <= 20_000_000,
                  flags & 0x0008 == 0 else { break }  // no data descriptors
            let name = String(bytes: bytes[nameStart..<(nameStart + nameLength)],
                              encoding: .utf8) ?? ""
            let payload = Array(bytes[dataStart..<dataEnd])
            if method == 0, payload.count == uncompressedSize {
                entries.append((name: name, data: Data(payload)))
            } else if method == 8, uncompressedSize > 0,
                      let inflated = inflate(payload, expectedSize: uncompressedSize) {
                entries.append((name: name, data: inflated))
            }
            offset = dataEnd
        }
        return entries
    }

    private static func inflate(_ compressed: [UInt8], expectedSize: Int) -> Data? {
        guard !compressed.isEmpty, expectedSize > 0 else { return nil }
        var output = [UInt8](repeating: 0, count: expectedSize)
        let decodedCount = output.withUnsafeMutableBufferPointer { destination -> Int in
            compressed.withUnsafeBufferPointer { source -> Int in
                guard let destinationBase = destination.baseAddress,
                      let sourceBase = source.baseAddress else { return 0 }
                return compression_decode_buffer(
                    destinationBase, destination.count,
                    sourceBase, source.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard decodedCount == expectedSize else { return nil }
        return Data(output)
    }

    // MARK: Applying an import

    /// Merges a confirmed preview into the library and returns a summary.
    /// Existing playlists (matched by name) gain only non-duplicate
    /// tracks; favourites and history are deduplicated the same way.
    @discardableResult
    func applyApolloImport(_ preview: ApolloImportPreview,
                           summaryPrefix: String = "Apollo import") -> String {
        var playlistsCreated = 0
        var playlistsUpdated = 0
        var tracksAdded = 0
        var duplicatesSkipped = 0

        // Existing tracks by dedupe key, so favourites can reuse the
        // copy already in a playlist (heart state stays consistent).
        var knownByKey: [String: Track] = [:]
        for playlist in playlists {
            for track in playlist.tracks where knownByKey[Self.importKey(for: track)] == nil {
                knownByKey[Self.importKey(for: track)] = track
            }
        }
        for track in favourites where knownByKey[Self.importKey(for: track)] == nil {
            knownByKey[Self.importKey(for: track)] = track
        }

        for group in preview.groups {
            var seen = Set<String>()
            var incoming: [Track] = []
            for track in group.tracks {
                let key = Self.importKey(for: track)
                if seen.contains(key) {
                    duplicatesSkipped += 1
                } else {
                    seen.insert(key)
                    incoming.append(track)
                }
            }
            if let index = playlists.firstIndex(where: {
                Self.normalisedName($0.name) == Self.normalisedName(group.name)
            }) {
                if playlists[index].youtubePlaylistID == nil,
                   let youtubeID = group.youtubePlaylistID {
                    playlists[index].youtubePlaylistID = youtubeID
                    if playlists[index].syncToYouTube == nil {
                        playlists[index].syncToYouTube = true
                    }
                }
                let existingKeys = Set(playlists[index].tracks.map {
                    Self.importKey(for: $0)
                })
                var addedHere = 0
                for track in incoming {
                    if existingKeys.contains(Self.importKey(for: track)) {
                        duplicatesSkipped += 1
                    } else {
                        playlists[index].tracks.append(track)
                        addedHere += 1
                        if knownByKey[Self.importKey(for: track)] == nil {
                            knownByKey[Self.importKey(for: track)] = track
                        }
                    }
                }
                if addedHere > 0 { playlistsUpdated += 1 }
                tracksAdded += addedHere
            } else {
                playlists.append(Playlist(
                    id: UUID().uuidString, name: group.name,
                    youtubePlaylistID: group.youtubePlaylistID,
                    syncToYouTube: group.youtubePlaylistID != nil ? true : nil,
                    tracks: incoming))
                playlistsCreated += 1
                tracksAdded += incoming.count
                for track in incoming where knownByKey[Self.importKey(for: track)] == nil {
                    knownByKey[Self.importKey(for: track)] = track
                }
            }
        }

        var favouritesAdded = 0
        let favouriteKeys = Set(favourites.map { Self.importKey(for: $0) })
        var seenFavouriteKeys = Set<String>()
        for track in preview.favouriteTracks {
            let key = Self.importKey(for: track)
            if favouriteKeys.contains(key) || seenFavouriteKeys.contains(key) {
                continue
            }
            seenFavouriteKeys.insert(key)
            favourites.append(knownByKey[key] ?? track)
            favouritesAdded += 1
        }

        var historyAdded = 0
        if !preview.historyTracks.isEmpty {
            let existingKeys = Set(history.map { Self.importKey(for: $0) })
            var merged: [Track] = []
            var mergedKeys = Set<String>()
            for track in preview.historyTracks + history {
                let key = Self.importKey(for: track)
                if mergedKeys.contains(key) { continue }
                mergedKeys.insert(key)
                merged.append(knownByKey[key] ?? track)
                if !existingKeys.contains(key) { historyAdded += 1 }
            }
            history = Array(merged.prefix(100))
        }

        if preview.applyDarkTheme { appearance = .dark }
        if let index = preview.themeIndex, index >= 0, index < 20 {
            themeIndex = index
        }
        save()

        var parts: [String] = []
        if playlistsCreated > 0 {
            parts.append("\(playlistsCreated) playlist\(playlistsCreated == 1 ? "" : "s") created")
        }
        if playlistsUpdated > 0 {
            parts.append("\(playlistsUpdated) updated")
        }
        parts.append("\(tracksAdded) track\(tracksAdded == 1 ? "" : "s") added")
        if duplicatesSkipped > 0 {
            parts.append("\(duplicatesSkipped) duplicate\(duplicatesSkipped == 1 ? "" : "s") skipped")
        }
        if favouritesAdded > 0 {
            parts.append("\(favouritesAdded) favourite\(favouritesAdded == 1 ? "" : "s") added")
        }
        if historyAdded > 0 {
            parts.append("\(historyAdded) history track\(historyAdded == 1 ? "" : "s") added")
        }
        let summary = summaryPrefix + ": " + parts.joined(separator: ", ") + "."
        importMessage = summary
        return summary
    }

    /// Shareable build: no preloaded library. First launch is an
    /// empty library with import options in the Library tab.
    func seedApolloLibraryIfNeeded() {}

    /// Parses pasted text / CSV into metadata tracks (existing paste flow).
    /// Structured CSV goes through the Apollo parser; plain
    /// "Artist - Title" lists are split line by line. URL-only lines are
    /// skipped — a playlist URL alone contains no tracklist we can
    /// legitimately fetch without that service's API.
    static func parseTracklist(_ text: String) -> [Track] {
        let lines = text.split(separator: "\n").map {
            String($0).trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }
        let dashLines = lines.filter { $0.contains(" - ") }
        let firstLine = lines.first ?? ""
        let looksLikeCSV = isHeaderRow(tokeniseCSV(firstLine, delimiter: ",").first ?? [])
            || isHeaderRow(tokeniseCSV(firstLine, delimiter: ";").first ?? [])
            || isHeaderRow(tokeniseCSV(firstLine, delimiter: "\t").first ?? [])
        if !looksLikeCSV, !lines.isEmpty, dashLines.count * 2 >= lines.count {
            var tracks: [Track] = []
            for (index, line) in lines.enumerated() {
                let lower = line.lowercased()
                if lower.hasPrefix("http://") || lower.hasPrefix("https://") { continue }
                var title = line
                var artist = ""
                if line.contains(" - ") {
                    let parts = line.split(separator: "-", maxSplits: 1).map {
                        String($0).trimmingCharacters(in: .whitespaces)
                    }
                    if parts.count == 2 { artist = parts[0]; title = parts[1] }
                }
                title = cleanedTitle(title)
                artist = cleanedArtist(artist)
                guard !title.isEmpty else { continue }
                tracks.append(Track(id: "imported-\(UUID().uuidString)-\(index)",
                                    title: title, artist: artist, album: "",
                                    duration: nil, artworkURL: nil,
                                    artworkFileName: nil, source: .metadata,
                                    fileName: nil, streamURL: nil))
            }
            return tracks
        }
        let preview = parseApolloCSV(text: text, fallbackPlaylistName: "Imported Playlist")
        return preview.groups.flatMap { $0.tracks }
    }

    @discardableResult
    func importPlaylist(name: String, tracks: [Track]) -> Playlist {
        let playlist = Playlist(id: UUID().uuidString,
                                name: name.isEmpty ? "Imported Playlist" : name,
                                tracks: tracks)
        playlists.append(playlist)
        save()
        return playlist
    }

    func replaceTracks(in playlist: Playlist, with tracks: [Track]) {
        guard let index = playlists.firstIndex(where: { $0.id == playlist.id }) else { return }
        playlists[index].tracks = tracks
        save()
    }

    // MARK: Backup & restore
    func backupFileURL() -> URL {
        save()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let name = "NocturneMusic-Backup-\(formatter.string(from: Date())).json"
        let target = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let source = Self.documentsURL.appendingPathComponent("library.json")
        try? FileManager.default.removeItem(at: target)
        try? FileManager.default.copyItem(at: source, to: target)
        return target
    }

    /// Restores playlists/favourites/history/local-track metadata from a
    /// backup JSON. Audio files themselves are not inside the backup.
    func restoreBackup(from url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        struct State: Codable {
            var localTracks: [Track]
            var playlists: [Playlist]
            var favourites: [Track]
            var history: [Track]
        }
        guard let data = try? Data(contentsOf: url),
              let state = try? JSONDecoder().decode(State.self, from: data) else {
            return false
        }
        // Keep only local tracks whose files still exist on this phone.
        localTracks = state.localTracks.filter { track in
            guard let fileURL = Self.localFileURL(for: track) else { return false }
            return FileManager.default.fileExists(atPath: fileURL.path)
        }
        playlists = state.playlists
        favourites = state.favourites
        history = state.history
        save()
        return true
    }

    // MARK: Custom background picture
    private var backgroundURL: URL {
        Self.documentsURL.appendingPathComponent("custom-background.jpg")
    }

    func setCustomBackground(imageData: Data) {
        if let image = UIImage(data: imageData),
           let jpeg = image.jpegData(compressionQuality: 0.85) {
            try? jpeg.write(to: backgroundURL, options: .atomic)
            backgroundVersion += 1
        }
    }

    func clearCustomBackground() {
        try? FileManager.default.removeItem(at: backgroundURL)
        backgroundVersion += 1
    }

    var customBackgroundImage: UIImage? {
        _ = backgroundVersion
        guard let data = try? Data(contentsOf: backgroundURL) else { return nil }
        return UIImage(data: data)
    }
}
