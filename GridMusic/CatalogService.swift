import Foundation

/// Legitimate public sources only:
///  - Apple Marketing Tools RSS for the India top-songs chart
///  - iTunes Search API for song previews and podcast discovery
///  - Podcast RSS feeds for episodes
enum CatalogService {

    // MARK: India chart (Apple RSS)

    private struct ChartResponse: Decodable {
        struct Feed: Decodable { var results: [Result] }
        struct Result: Decodable {
            var id: String
            var name: String
            var artistName: String
            var artworkUrl100: String?
            var url: String?
        }
        var feed: Feed
    }

    static func indiaTopSongs(limit: Int = 25) async throws -> [ChartSong] {
        try await topSongs(country: "in", limit: limit)
    }

    static func topSongs(country: String, limit: Int = 25) async throws -> [ChartSong] {
        let urlString = "https://rss.marketingtools.apple.com/api/v2/\(country)/music/most-played/\(limit)/songs.json"
        guard let url = URL(string: urlString) else { return [] }
        let (data, _) = try await URLSession.shared.data(from: url)
        let decoded = try JSONDecoder().decode(ChartResponse.self, from: data)
        return decoded.feed.results.map { result in
            ChartSong(id: result.id, title: result.name, artist: result.artistName,
                      artworkURL: result.artworkUrl100?.replacingOccurrences(
                        of: "100x100bb", with: "400x400bb"),
                      appleMusicURL: result.url)
        }
    }

    // MARK: iTunes Search

    private struct SearchResponse: Decodable {
        var results: [Item]
    }
    private struct Item: Decodable {
        var trackId: Int?
        var collectionId: Int?
        var trackName: String?
        var collectionName: String?
        var artistName: String?
        var previewUrl: String?
        var artworkUrl100: String?
        var feedUrl: String?
        var trackTimeMillis: Int?
    }

    private static func searchURL(term: String, media: String, entity: String) -> URL? {
        var components = URLComponents(string: "https://itunes.apple.com/search")
        components?.queryItems = [
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "media", value: media),
            URLQueryItem(name: "entity", value: entity),
            URLQueryItem(name: "limit", value: "30"),
            URLQueryItem(name: "country", value: "IN")
        ]
        return components?.url
    }

    /// Official 30-second previews, clearly labelled as previews in the UI.
    static func searchSongs(term: String) async throws -> [Track] {
        guard let url = searchURL(term: term, media: "music", entity: "song") else { return [] }
        let (data, _) = try await URLSession.shared.data(from: url)
        let decoded = try JSONDecoder().decode(SearchResponse.self, from: data)
        return decoded.results.compactMap { item in
            guard let preview = item.previewUrl, let title = item.trackName else { return nil }
            return Track(id: "preview-\(item.trackId ?? 0)-\(title)",
                         title: title,
                         artist: item.artistName ?? "",
                         album: item.collectionName ?? "",
                         duration: 30,
                         artworkURL: item.artworkUrl100?.replacingOccurrences(
                            of: "100x100bb", with: "400x400bb"),
                         artworkFileName: nil,
                         source: .preview,
                         fileName: nil,
                         streamURL: preview)
        }
    }

    static func searchPodcasts(term: String) async throws -> [Podcast] {
        guard let url = searchURL(term: term, media: "podcast", entity: "podcast") else { return [] }
        let (data, _) = try await URLSession.shared.data(from: url)
        let decoded = try JSONDecoder().decode(SearchResponse.self, from: data)
        return decoded.results.compactMap { item in
            guard let feed = item.feedUrl, let title = item.collectionName ?? item.trackName else {
                return nil
            }
            return Podcast(id: "podcast-\(item.collectionId ?? 0)-\(title)",
                           title: title,
                           author: item.artistName ?? "",
                           artworkURL: item.artworkUrl100?.replacingOccurrences(
                            of: "100x100bb", with: "400x400bb"),
                           feedURL: feed)
        }
    }

    // MARK: Podcast episodes (RSS)

    static func episodes(for podcast: Podcast) async throws -> [Track] {
        guard let url = URL(string: podcast.feedURL) else { return [] }
        let (data, _) = try await URLSession.shared.data(from: url)
        let parser = PodcastFeedParser(podcast: podcast)
        return parser.parse(data: data)
    }
}

/// Minimal RSS parser: item title + enclosure URL + duration.
final class PodcastFeedParser: NSObject, XMLParserDelegate {
    private let podcast: Podcast
    private var episodes: [Track] = []
    private var inItem = false
    private var currentElement = ""
    private var title = ""
    private var enclosureURL: String?
    private var durationText = ""
    private var textBuffer = ""

    init(podcast: Podcast) {
        self.podcast = podcast
    }

    func parse(data: Data) -> [Track] {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
        return episodes
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?,
                attributes attributeDict: [String: String]) {
        currentElement = elementName
        textBuffer = ""
        if elementName == "item" {
            inItem = true
            title = ""
            enclosureURL = nil
            durationText = ""
        }
        if inItem && elementName == "enclosure" {
            enclosureURL = attributeDict["url"]
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        textBuffer += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?) {
        guard inItem else { return }
        let value = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        switch elementName {
        case "title":
            if title.isEmpty { title = value }
        case "itunes:duration":
            durationText = value
        case "item":
            if let stream = enclosureURL, !title.isEmpty {
                episodes.append(Track(
                    id: "episode-\(stream)",
                    title: title,
                    artist: podcast.title,
                    album: podcast.author,
                    duration: Self.parseDuration(durationText),
                    artworkURL: podcast.artworkURL,
                    artworkFileName: nil,
                    source: .podcast,
                    fileName: nil,
                    streamURL: stream))
            }
            inItem = false
        default:
            break
        }
        textBuffer = ""
    }

    private static func parseDuration(_ text: String) -> Double? {
        if let seconds = Double(text) { return seconds }
        let parts = text.split(separator: ":").compactMap { Double($0) }
        if parts.count == 3 { return parts[0] * 3600 + parts[1] * 60 + parts[2] }
        if parts.count == 2 { return parts[0] * 60 + parts[1] }
        return nil
    }
}
