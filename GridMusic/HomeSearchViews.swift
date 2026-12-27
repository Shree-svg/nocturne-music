import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.openURL) private var openURL
    @State private var chart: [ChartSong] = []
    @State private var chartError: String?
    @State private var loadingChart = false
    @State private var quickPicks: [Track] = []
    @State private var customising = false

    static let countries: [(code: String, name: String)] = [
        ("in", "India"), ("us", "United States"), ("gb", "United Kingdom"),
        ("pk", "Pakistan"), ("bd", "Bangladesh"), ("np", "Nepal"),
        ("lk", "Sri Lanka"), ("ae", "UAE"), ("ca", "Canada"), ("au", "Australia")
    ]

    static let moods: [(name: String, query: String, icon: String)] = [
        ("Chill", "chill acoustic", "leaf"),
        ("Workout", "workout hits", "figure.run"),
        ("Focus", "lofi focus beats", "brain.head.profile"),
        ("Party", "party hits", "party.popper"),
        ("Sad", "sad songs", "cloud.rain"),
        ("Romantic", "romantic love songs", "heart"),
        ("Bollywood", "bollywood hits", "film"),
        ("Punjabi", "punjabi hits", "music.mic"),
        ("Hip-Hop", "hip hop hits", "headphones"),
        ("Rock", "rock classics", "guitars")
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header
                    if libraryIsEmpty {
                        emptyLibrary
                    } else if let recent = store.history.first {
                        continueListening(recent)
                    }
                    ForEach(store.homeSectionOrder) { section in
                        if !store.hiddenHomeSections.contains(section.rawValue) {
                            sectionView(section)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
            .background(NocturneDesign.background)
            .navigationTitle("Nocturne Music")
            .toolbar {
                Button {
                    customising = true
                } label: {
                    Label("Rearrange Home", systemImage: "slider.horizontal.3")
                }
            }
            .sheet(isPresented: $customising) {
                HomeCustomiseView()
                    .environmentObject(store)
            }
        }
        .task {
            await loadChart()
            await loadQuickPicks()
        }
    }

    @ViewBuilder
    private func sectionView(_ section: HomeSection) -> some View {
        switch section {
        case .chart: chartSection
        case .quickPicks: quickPicksSection
        case .moods: moodsSection
        case .playlist5: playlistSection
        case .recent:
            if !store.history.isEmpty {
                trackListSection(title: "Recently played",
                                 tracks: Array(store.history.prefix(10)))
            } else {
                EmptyView()
            }
        case .favourites:
            if !store.favourites.isEmpty {
                trackListSection(title: "Favourites",
                                 tracks: Array(store.favourites.prefix(10)))
            } else {
                EmptyView()
            }
        }
    }

    /// One dominant subject: the greeting. Everything below is quiet.
    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(greeting)
                .font(NocturneDesign.displayFont(.largeTitle))
            Text(libraryIsEmpty
                 ? "Your library is empty. Add your music and it will live here."
                 : "Pick up where you left off, or find something new.")
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        case 17..<22: return "Good evening"
        default: return "Good night"
        }
    }

    private var libraryIsEmpty: Bool {
        store.playlists.isEmpty && store.localTracks.isEmpty
            && store.history.isEmpty && store.favourites.isEmpty
    }

    /// First run: say the one next step, in plain words.
    private var emptyLibrary: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "moon.fill")
                .font(.title2)
                .foregroundColor(store.theme.color)
            Text("Nothing here yet")
                .font(NocturneDesign.displayFont(.title2))
            Text("Tap Library below, then import your music — audio files, a playlist, or a backup from another app.")
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .flatSurface(cornerRadius: NocturneDesign.radiusLarge)
    }

    /// Continue listening: the most recent track, large.
    private func continueListening(_ track: Track) -> some View {
        Button {
            handleTrackTap(track, in: store.history, index: 0,
                           player: player, openURL: openURL)
        } label: {
            HStack(spacing: 16) {
                ArtworkView(track: track, size: 88,
                            cornerRadius: NocturneDesign.radiusMedium)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Continue listening")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(track.title)
                        .font(NocturneDesign.displayFont(.title3))
                        .foregroundColor(.primary)
                        .lineLimit(2)
                    Text(track.artist.isEmpty ? track.sourceLabel : track.artist)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "play.fill")
                    .font(.title3)
                    .foregroundColor(store.theme.color)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var chartSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Top Songs").font(.headline)
                Spacer()
                Menu {
                    ForEach(Array(Self.countries.enumerated()), id: \.offset) { _, country in
                        Button(country.name) {
                            store.chartCountry = country.code
                            chart = []
                            Task { await loadChart() }
                        }
                    }
                } label: {
                    Label(countryName, systemImage: "globe")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(store.theme.color)
                }
            }
            if loadingChart {
                ProgressView().frame(maxWidth: .infinity)
            } else if chart.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(chartError ?? "Chart unavailable right now.")
                        .font(.subheadline).foregroundColor(.secondary)
                    Button("Retry") { Task { await loadChart() } }
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(Array(chart.enumerated()), id: \.element.id) { index, song in
                            Button {
                                Task { await playChartSong(song) }
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    ArtworkView(track: nil, artworkURL: song.artworkURL,
                                                size: 130, cornerRadius: NocturneDesign.radiusMedium)
                                    Text("\(index + 1). \(song.title)")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(.primary)
                                        .lineLimit(1)
                                    Text(song.artist)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                    Text("30-second preview")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                                .frame(width: 130, alignment: .leading)
                            }
                        }
                    }
                }
            }
        }
    }

    private var countryName: String {
        Self.countries.first { $0.code == store.chartCountry }?.name ?? "India"
    }

    private var quickPicksSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Quick Picks").font(.headline)
            Text("From artists in your listening history.")
                .font(.caption).foregroundColor(.secondary)
            if quickPicks.isEmpty {
                Text("Play a few songs and quick picks will appear here.")
                    .font(.subheadline).foregroundColor(.secondary)
            } else {
                ForEach(Array(quickPicks.prefix(6).enumerated()),
                        id: \.element.id) { index, track in
                    Button {
                        handleTrackTap(track, in: quickPicks, index: index,
                                       player: player, openURL: openURL)
                    } label: {
                        TrackRow(track: track,
                                 isCurrent: player.currentTrack?.id == track.id,
                                 isPlaying: player.isPlaying)
                    }
                    .buttonStyle(.plain)
                    if index < min(quickPicks.count, 6) - 1 {
                        Divider()
                    }
                }
            }
        }
    }

    private var moodsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Moods and genres").font(.headline)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())],
                      spacing: 10) {
                ForEach(Array(Self.moods.enumerated()), id: \.offset) { _, mood in
                    NavigationLink {
                        MoodResultsView(title: mood.name, query: mood.query)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: mood.icon)
                                .foregroundColor(store.theme.color)
                            Text(mood.name).font(.subheadline.weight(.medium))
                            Spacer()
                        }
                        .padding(.vertical, 14)
                        .padding(.horizontal, 14)
                        .foregroundColor(.primary)
                        .flatSurface()
                    }
                }
            }
        }
    }

    private var playlistSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(EmbeddedPlaylist.name).font(.headline)
            Text(EmbeddedPlaylist.tracks.isEmpty ? "Import a playlist in Library and it will show here." : "\(EmbeddedPlaylist.tracks.count) tracks")
                .font(.caption).foregroundColor(.secondary)
            ForEach(Array(EmbeddedPlaylist.tracks.prefix(8).enumerated()),
                    id: \.element.id) { index, track in
                Button {
                    handleTrackTap(track, in: EmbeddedPlaylist.tracks, index: index,
                                   player: player, openURL: openURL)
                } label: {
                    TrackRow(track: track)
                }
                .buttonStyle(.plain)
            }
            if !EmbeddedPlaylist.tracks.isEmpty {
                NavigationLink {
                    TrackListView(title: EmbeddedPlaylist.name,
                                  subtitle: nil,
                                  tracks: EmbeddedPlaylist.tracks)
                } label: {
                    Text("See all \(EmbeddedPlaylist.tracks.count) tracks")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(store.theme.color)
                }
            }
        }
    }

    private func trackListSection(title: String, tracks: [Track]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                Button {
                    handleTrackTap(track, in: tracks, index: index,
                                   player: player, openURL: openURL)
                } label: {
                    TrackRow(track: track,
                             isCurrent: player.currentTrack?.id == track.id,
                             isPlaying: player.isPlaying)
                }
                .buttonStyle(.plain)
                if index < tracks.count - 1 {
                    Divider()
                }
            }
        }
    }

    private func loadChart() async {
        guard chart.isEmpty else { return }
        loadingChart = true
        do {
            chart = try await CatalogService.topSongs(country: store.chartCountry)
            chartError = nil
        } catch {
            chartError = "Could not load the chart. Check your connection."
        }
        loadingChart = false
    }

    private func loadQuickPicks() async {
        let artists = Array(Set(store.history.map { $0.artist }
            .filter { !$0.isEmpty })).prefix(3)
        guard !artists.isEmpty else { return }
        var picks: [Track] = []
        for artist in artists {
            if let results = try? await CatalogService.searchSongs(term: artist) {
                picks.append(contentsOf: results.prefix(3))
            }
        }
        quickPicks = picks
    }

    private func playChartSong(_ song: ChartSong) async {
        do {
            let results = try await CatalogService.searchSongs(
                term: "\(song.artist) \(song.title)")
            if let first = results.first {
                player.playSingle(first)
            } else if let link = song.appleMusicURL, let url = URL(string: link) {
                openURL(url)
            }
        } catch {
            if let link = song.appleMusicURL, let url = URL(string: link) {
                openURL(url)
            }
        }
    }
}

struct HomeCustomiseView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Drag to reorder · toggle to show or hide") {
                    ForEach(store.homeSectionOrder) { section in
                        HStack {
                            Text(section.rawValue)
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { !store.hiddenHomeSections.contains(section.rawValue) },
                                set: { store.setHomeSection(section, visible: $0) }))
                                .labelsHidden()
                        }
                    }
                    .onMove { from, to in
                        store.moveHomeSection(fromOffsets: from, toOffset: to)
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Rearrange Home")
            .toolbar {
                Button("Done") { dismiss() }
            }
        }
    }
}

struct MoodResultsView: View {
    var title: String
    var query: String
    @State private var tracks: [Track] = []
    @State private var loading = true
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.openURL) private var openURL

    var body: some View {
        List {
            if loading {
                HStack { ProgressView(); Text("Loading previews…") }
            }
            ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                Button {
                    handleTrackTap(track, in: tracks, index: index,
                                   player: player, openURL: openURL)
                } label: {
                    TrackRow(track: track,
                             isCurrent: player.currentTrack?.id == track.id,
                             isPlaying: player.isPlaying)
                }
            }
        }
        .navigationTitle(title)
        .task {
            tracks = (try? await CatalogService.searchSongs(term: query)) ?? []
            loading = false
        }
    }
}

struct TrackListView: View {
    var title: String
    var subtitle: String?
    var tracks: [Track]
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.openURL) private var openURL

    var body: some View {
        List {
            if let subtitle = subtitle {
                Text(subtitle).font(.caption).foregroundColor(.secondary)
            }
            ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                Button {
                    handleTrackTap(track, in: tracks, index: index,
                                   player: player, openURL: openURL)
                } label: {
                    TrackRow(track: track,
                             isCurrent: player.currentTrack?.id == track.id,
                             isPlaying: player.isPlaying)
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct SearchView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.openURL) private var openURL
    @State private var query = ""
    @State private var results: [Track] = []
    @State private var suggestions: [String] = []
    @State private var searching = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            List {
                if query.isEmpty && !store.recentSearches.isEmpty {
                    Section("Recent searches") {
                        ForEach(store.recentSearches, id: \.self) { term in
                            Button(term) {
                                query = term
                                Task { await search() }
                            }
                            .foregroundColor(.primary)
                        }
                        Button("Clear recent searches", role: .destructive) {
                            store.clearRecentSearches()
                        }
                    }
                }
                if !suggestions.isEmpty && results.isEmpty {
                    Section("Suggestions") {
                        ForEach(suggestions, id: \.self) { suggestion in
                            Button {
                                query = suggestion
                                Task { await search() }
                            } label: {
                                Label(suggestion, systemImage: "magnifyingglass")
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(NocturneDesign.surface,
                                                in: Capsule())
                                    .overlay(Capsule()
                                        .stroke(NocturneDesign.hairline,
                                                lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .foregroundColor(.primary)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        }
                    }
                }
                if searching {
                    HStack { ProgressView(); Text("Searching…") }
                }
                if let message = message {
                    Text(message).font(.subheadline).foregroundColor(.secondary)
                }
                ForEach(Array(results.enumerated()), id: \.element.id) { index, track in
                    Button {
                        handleTrackTap(track, in: results, index: index,
                                       player: player, openURL: openURL)
                    } label: {
                        TrackRow(track: track,
                                 isCurrent: player.currentTrack?.id == track.id,
                                 isPlaying: player.isPlaying)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(NocturneDesign.background)
            .navigationTitle("Search")
            .searchable(text: $query, prompt: "Song or artist")
            .onSubmit(of: .search) { Task { await search() } }
            .onChange(of: query) { _, newValue in
                Task { await updateSuggestions(for: newValue) }
            }
            .overlay {
                if results.isEmpty && !searching && message == nil &&
                   query.isEmpty && store.recentSearches.isEmpty {
                    VStack(spacing: 8) {
                        Text("Search")
                            .font(NocturneDesign.displayFont(.title2))
                        Text("Songs play as official 30-second previews. For full songs, import your own files in Library.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(32)
                }
            }
        }
    }

    private func updateSuggestions(for term: String) async {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            suggestions = []
            return
        }
        // Lightweight suggestions from catalogue matches.
        if let matches = try? await CatalogService.searchSongs(term: trimmed) {
            var seen = Set<String>()
            var list: [String] = []
            for track in matches {
                for candidate in [track.artist, "\(track.artist) \(track.title)"] {
                    if !candidate.isEmpty && !seen.contains(candidate.lowercased()) {
                        seen.insert(candidate.lowercased())
                        list.append(candidate)
                    }
                }
                if list.count >= 6 { break }
            }
            if query == term { suggestions = list }
        }
    }

    private func search() async {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        searching = true
        message = nil
        suggestions = []
        store.recordSearch(term)
        do {
            results = try await CatalogService.searchSongs(term: term)
            if results.isEmpty { message = "No previews found for “\(term)”." }
        } catch {
            results = []
            message = "Search failed. Check your connection and try again."
        }
        searching = false
    }
}
