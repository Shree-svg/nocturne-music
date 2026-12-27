import Foundation

struct LyricLine: Identifiable, Hashable {
    var id: Int
    var time: Double?   // nil for plain (untimed) lyrics
    var text: String
}

struct LyricsResult {
    var lines: [LyricLine]
    var isSynced: Bool
}

/// Lyrics from the public LRCLIB API, cached on-device.
enum LyricsService {
    private struct Response: Decodable {
        var plainLyrics: String?
        var syncedLyrics: String?
    }

    private static var cacheURL: URL {
        LibraryStore.documentsURL.appendingPathComponent("lyrics-cache.json")
    }

    static func lyrics(title: String, artist: String) async -> LyricsResult? {
        let key = "\(artist.lowercased())|\(title.lowercased())"
        if let cached = loadCache()[key] {
            return parse(cached)
        }
        var components = URLComponents(string: "https://lrclib.net/api/get")
        components?.queryItems = [
            URLQueryItem(name: "artist_name", value: artist),
            URLQueryItem(name: "track_name", value: title)
        ]
        guard let url = components?.url,
              let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let decoded = try? JSONDecoder().decode(Response.self, from: data) else {
            return nil
        }
        let raw = decoded.syncedLyrics ?? decoded.plainLyrics ?? ""
        guard !raw.isEmpty else { return nil }
        var cache = loadCache()
        cache[key] = raw
        saveCache(cache)
        return parse(raw)
    }

    private static func loadCache() -> [String: String] {
        guard let data = try? Data(contentsOf: cacheURL),
              let decoded = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private static func saveCache(_ cache: [String: String]) {
        if let data = try? JSONEncoder().encode(cache) {
            try? data.write(to: cacheURL, options: .atomic)
        }
    }

    /// Parses LRC format ([mm:ss.xx] line) or plain text.
    static func parse(_ raw: String) -> LyricsResult {
        var lines: [LyricLine] = []
        var synced = false
        var index = 0
        for rawLine in raw.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine)
            if line.hasPrefix("["), let close = line.firstIndex(of: "]") {
                let stamp = String(line[line.index(after: line.startIndex)..<close])
                let text = String(line[line.index(after: close)...])
                    .trimmingCharacters(in: .whitespaces)
                if let time = parseTimestamp(stamp) {
                    synced = true
                    lines.append(LyricLine(id: index, time: time,
                                           text: text.isEmpty ? "♪" : text))
                    index += 1
                    continue
                }
            }
            let text = line.trimmingCharacters(in: .whitespaces)
            if !text.isEmpty {
                lines.append(LyricLine(id: index, time: nil, text: text))
                index += 1
            }
        }
        return LyricsResult(lines: lines, isSynced: synced)
    }

    private static func parseTimestamp(_ stamp: String) -> Double? {
        let parts = stamp.split(separator: ":")
        guard parts.count == 2,
              let minutes = Double(parts[0]),
              let seconds = Double(parts[1]) else { return nil }
        return minutes * 60 + seconds
    }
}
