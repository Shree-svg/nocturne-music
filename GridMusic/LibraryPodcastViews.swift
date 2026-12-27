import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.openURL) private var openURL
    @State private var showingImporter = false
    @State private var showingNewPlaylist = false
    @State private var showingImportPlaylist = false
    @State private var showingApolloPicker = false
    @State private var showingSpotifyImport = false
    @State private var showingAppleImport = false
    @State private var showingTuneMyMusic = false
    @State private var apolloPreview: ApolloImportPreview?
    @State private var newPlaylistName = ""
    @State private var navigationPath: [String] = []

    var body: some View {
        NavigationStack(path: $navigationPath) {
            List {
                Section("Add music") {
                    Button {
                        showingApolloPicker = true
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("Import Apollo backup",
                                  systemImage: "tray.and.arrow.down")
                                .foregroundColor(.primary)
                            Text("Apollo's backup .zip, backup.json, or a CSV export. You see a preview before anything is added.")
                                .font(.caption).foregroundColor(.secondary)
                        }
                    }
                    Button {
                        showingImporter = true
                    } label: {
                        Label("Import audio files", systemImage: "square.and.arrow.down")
                            .foregroundColor(.primary)
                    }
                    Button {
                        showingImportPlaylist = true
                    } label: {
                        Label("Import a playlist (CSV or paste)", systemImage: "text.badge.plus")
                            .foregroundColor(.primary)
                    }
                    Button {
                        showingSpotifyImport = true
                    } label: {
                        Label("Import from Spotify", systemImage: "music.note")
                            .foregroundColor(.primary)
                    }
                    Button {
                        showingAppleImport = true
                    } label: {
                        Label("Import from Apple Music", systemImage: "apple.logo")
                            .foregroundColor(.primary)
                    }
                    Button {
                        showingTuneMyMusic = true
                    } label: {
                        Label("Transfer with TuneMyMusic", systemImage: "arrow.left.arrow.right")
                            .foregroundColor(.primary)
                    }
                    if let message = store.importMessage {
                        Text(message).font(.caption).foregroundColor(.secondary)
                    }
                }

                Section("Your music") {
                    NavigationLink {
                        LocalTracksView()
                    } label: {
                        Label("Local Files (\(store.localTracks.count))",
                              systemImage: "folder")
                    }
                    NavigationLink {
                        TrackListView(title: "Favourites", subtitle: nil,
                                      tracks: store.favourites)
                    } label: {
                        Label("Favourites (\(store.favourites.count))",
                              systemImage: "heart")
                    }
                    NavigationLink {
                        TrackListView(title: "Listening History", subtitle: nil,
                                      tracks: store.history)
                    } label: {
                        Label("Listening History", systemImage: "clock.arrow.circlepath")
                    }
                    NavigationLink {
                        TrackListView(title: EmbeddedPlaylist.name,
                                      subtitle: "Tap a song to play the full official video in-app.",
                                      tracks: EmbeddedPlaylist.tracks)
                    } label: {
                        Label("\(EmbeddedPlaylist.name) (\(EmbeddedPlaylist.tracks.count))", systemImage: "music.note.list")
                    }
                }

                Section("Playlists") {
                    ForEach(store.playlists) { playlist in
                        NavigationLink {
                            PlaylistDetailView(playlistID: playlist.id)
                        } label: {
                            HStack(spacing: 12) {
                                Image("NocturneLogo")
                                    .resizable().scaledToFill()
                                    .frame(width: 44, height: 44)
                                    .clipShape(RoundedRectangle(
                                        cornerRadius: NocturneDesign.radiusSmall))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(playlist.name)
                                        .foregroundColor(.primary)
                                    Text("\(playlist.tracks.count) tracks")
                                        .font(.caption).foregroundColor(.secondary)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 4)
                        }
                        .contextMenu {
                            if store.playlists.count > 1 {
                                Menu {
                                    ForEach(store.playlists.filter { $0.id != playlist.id }) { target in
                                        Button("Into \(target.name)") {
                                            store.mergePlaylist(playlist, into: target)
                                        }
                                    }
                                } label: {
                                    Label("Merge Playlist", systemImage: "arrow.triangle.merge")
                                }
                            }
                            Button(role: .destructive) {
                                store.deletePlaylist(playlist)
                            } label: {
                                Label("Delete Playlist", systemImage: "trash")
                            }
                        }
                    }
                    Button {
                        showingNewPlaylist = true
                    } label: {
                        Label("New Playlist", systemImage: "plus")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(NocturneDesign.background)
            .navigationTitle("Library")
            .navigationDestination(for: String.self) { playlistID in
                PlaylistDetailView(playlistID: playlistID)
            }
            .onChange(of: store.pendingDeepLinkPlaylistID) { _, pending in
                guard let pending = pending else { return }
                store.pendingDeepLinkPlaylistID = nil
                if store.playlists.contains(where: { $0.id == pending }) {
                    navigationPath = [pending]
                }
            }
            .onAppear {
                if let pending = store.pendingDeepLinkPlaylistID,
                   store.playlists.contains(where: { $0.id == pending }) {
                    store.pendingDeepLinkPlaylistID = nil
                    navigationPath = [pending]
                }
            }
            .sheet(isPresented: $showingImporter) {
                DocumentPicker { urls in
                    store.importFiles(urls)
                }
            }
            .sheet(isPresented: $showingApolloPicker) {
                GenericDocumentPicker(
                    contentTypes: [.zip, .json, .commaSeparatedText,
                                   .tabSeparatedText, .plainText],
                    allowsMultipleSelection: true) { urls in
                    let preview = store.makeApolloPreview(urls: urls)
                    // Let the picker sheet finish dismissing first.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        if let preview = preview {
                            apolloPreview = preview
                        } else {
                            store.importMessage = "No songs found in that file. Pick Apollo's backup .zip, backup.json, or a CSV with title/artist columns."
                        }
                    }
                }
            }
            .sheet(item: $apolloPreview) { preview in
                ApolloImportPreviewView(preview: preview)
                    .environmentObject(store)
                    .environmentObject(player)
            }
            .sheet(isPresented: $showingSpotifyImport) {
                SpotifyImportView()
                    .environmentObject(store)
            }
            .sheet(isPresented: $showingAppleImport) {
                AppleMusicImportView()
                    .environmentObject(store)
            }
            .sheet(isPresented: $showingTuneMyMusic) {
                TuneMyMusicView()
                    .environmentObject(store)
            }
            .sheet(isPresented: $showingImportPlaylist) {
                ImportPlaylistView()
                    .environmentObject(store)
                    .environmentObject(player)
            }
            .alert("New Playlist", isPresented: $showingNewPlaylist) {
                TextField("Name", text: $newPlaylistName)
                Button("Create") {
                    store.createPlaylist(name: newPlaylistName)
                    newPlaylistName = ""
                }
                Button("Cancel", role: .cancel) { newPlaylistName = "" }
            }
        }
    }
}

struct LocalTracksView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.openURL) private var openURL

    var body: some View {
        List {
            if store.localTracks.isEmpty {
                Text("No local files yet. Use Import Audio Files in Library — full songs you own play offline here, with the equalizer applied.")
                    .font(.subheadline).foregroundColor(.secondary)
            }
            ForEach(Array(store.localTracks.enumerated()),
                    id: \.element.id) { index, track in
                Button {
                    handleTrackTap(track, in: store.localTracks, index: index,
                                   player: player, openURL: openURL)
                } label: {
                    TrackRow(track: track,
                             isCurrent: player.currentTrack?.id == track.id,
                             isPlaying: player.isPlaying)
                }
            }
            .onDelete { offsets in
                for offset in offsets {
                    store.deleteLocalTrack(store.localTracks[offset])
                }
            }
        }
        .navigationTitle("Local Files")
        .toolbar {
            Menu {
                Button("Sort by Title") { store.sortLocalTracks(byArtist: false) }
                Button("Sort by Artist") { store.sortLocalTracks(byArtist: true) }
            } label: {
                Label("Sort", systemImage: "arrow.up.arrow.down")
            }
        }
    }
}

struct PlaylistDetailView: View {
    var playlistID: String
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.openURL) private var openURL
    @State private var matching = false
    @State private var matchMessage: String?

    private var playlist: Playlist? {
        store.playlists.first { $0.id == playlistID }
    }

    var body: some View {
        List {
            PlaylistSyncSection(playlistID: playlistID)
            PlaylistTuneMyMusicSection(playlistID: playlistID)
            if let playlist = playlist {
                if playlist.tracks.isEmpty {
                    Text("Empty playlist. Long-press any song and choose Add to Playlist.")
                        .font(.subheadline).foregroundColor(.secondary)
                }
                ForEach(Array(playlist.tracks.enumerated()),
                        id: \.element.id) { index, track in
                    Button {
                        handleTrackTap(track, in: playlist.tracks, index: index,
                                       player: player, openURL: openURL)
                    } label: {
                        TrackRow(track: track,
                                 isCurrent: player.currentTrack?.id == track.id,
                                 isPlaying: player.isPlaying)
                    }
                }
                .onMove { from, to in
                    store.moveTracks(in: playlist, fromOffsets: from, toOffset: to)
                }
                .onDelete { offsets in
                    for offset in offsets {
                        store.remove(playlist.tracks[offset], from: playlist)
                    }
                }
                if let message = matchMessage {
                    Text(message).font(.caption).foregroundColor(.secondary)
                }
            }
        }
        .navigationTitle(playlist?.name ?? "Playlist")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            EditButton()
            Menu {
                Button("Sort by Title") {
                    if let playlist = playlist { store.sortPlaylist(playlist, byArtist: false) }
                }
                Button("Sort by Artist") {
                    if let playlist = playlist { store.sortPlaylist(playlist, byArtist: true) }
                }
                Divider()
                Button {
                    Task { await matchPreviews() }
                } label: {
                    Label(matching ? "Matching…" : "Match Catalogue Previews",
                          systemImage: "wand.and.stars")
                }
                .disabled(matching)
            } label: {
                Label("Options", systemImage: "ellipsis.circle")
            }
        }
    }

    /// Replaces metadata tracks with official previews where a match exists.
    private func matchPreviews() async {
        guard let playlist = playlist else { return }
        matching = true
        var updated: [Track] = []
        var matched = 0
        for track in playlist.tracks {
            if track.isPlayableInApp {
                updated.append(track)
                continue
            }
            let term = track.artist.isEmpty ? track.title : "\(track.artist) \(track.title)"
            if let results = try? await CatalogService.searchSongs(term: term),
               let first = results.first {
                updated.append(first)
                matched += 1
            } else {
                updated.append(track)
            }
        }
        store.replaceTracks(in: playlist, with: updated)
        matchMessage = "Matched \(matched) of \(playlist.tracks.count) tracks to official previews. Unmatched tracks still open a YouTube Music search."
        matching = false
    }
}

struct ImportPlaylistView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var pasted = ""
    @State private var showingCSVPicker = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Playlist name") {
                    TextField("e.g. Road Trip", text: $name)
                }
                Section("Paste a tracklist") {
                    TextEditor(text: $pasted)
                        .frame(minHeight: 140)
                    Text("One song per line: “Artist - Title”, or CSV with title/artist columns. For an Apollo backup (.zip / backup.json / CSV with playlists, favourites and history), use Import Apollo Backup in Library instead — it previews everything first. A playlist URL alone can't be read without those services' APIs, so paste the song list itself.")
                        .font(.caption).foregroundColor(.secondary)
                }
                Section {
                    Button {
                        showingCSVPicker = true
                    } label: {
                        Label("Import CSV File", systemImage: "doc.text")
                    }
                    Button("Create Playlist") {
                        create(from: pasted)
                    }
                    .disabled(pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if let message = message {
                        Text(message).font(.caption).foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle("Import Playlist")
            .toolbar {
                Button("Cancel") { dismiss() }
            }
            .sheet(isPresented: $showingCSVPicker) {
                GenericDocumentPicker(contentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText]) { urls in
                    guard let url = urls.first else { return }
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url),
                       let text = LibraryStore.decodeImportText(data) {
                        pasted = text
                        if name.isEmpty {
                            name = LibraryStore.cleanedPlaylistName(
                                fromFileName: url.lastPathComponent)
                        }
                    }
                }
            }
        }
    }

    private func create(from text: String) {
        let tracks = LibraryStore.parseTracklist(text)
        guard !tracks.isEmpty else {
            message = "No songs found. Paste lines like “Ed Sheeran - Perfect”."
            return
        }
        store.importPlaylist(name: name, tracks: tracks)
        dismiss()
    }
}

/// Confirmation sheet for an Apollo backup import: what was detected,
/// before anything is added to the library.
struct ApolloImportPreviewView: View {
    var preview: ApolloImportPreview
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Found in \(preview.fileNames.joined(separator: ", "))") {
                    Text("\(preview.groups.count) playlist\(preview.groups.count == 1 ? "" : "s") · \(preview.totalTracks) tracks")
                    if !preview.favouriteTracks.isEmpty {
                        Label("\(preview.favouriteTracks.count) favourites",
                              systemImage: "heart")
                    }
                    if !preview.historyTracks.isEmpty {
                        Label("\(preview.historyTracks.count) listening-history tracks",
                              systemImage: "clock.arrow.circlepath")
                    }
                    if !preview.emptyPlaylistNames.isEmpty {
                        Text("Empty in backup (skipped): \(preview.emptyPlaylistNames.joined(separator: ", "))")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    if preview.skippedRows > 0 {
                        Text("\(preview.skippedRows) blank/junk rows skipped")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Text("Playlists you already have (same name) gain only songs that aren't in them yet. Tapping an imported song opens the exact song on YouTube Music.")
                        .font(.caption).foregroundColor(.secondary)
                }
                ForEach(preview.groups) { group in
                    Section("\(group.name) — \(group.tracks.count) tracks") {
                        ForEach(Array(group.tracks.prefix(5).enumerated()),
                                id: \.offset) { _, track in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title).lineLimit(1)
                                if !track.artist.isEmpty {
                                    Text(track.artist)
                                        .font(.caption).foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        if group.tracks.count > 5 {
                            Text("+ \(group.tracks.count - 5) more")
                                .font(.caption).foregroundColor(.secondary)
                        }
                    }
                }
                Section {
                    Button {
                        _ = store.applyApolloImport(preview)
                        if preview.enableShuffle { player.shuffle = true }
                        dismiss()
                    } label: {
                        Label("Import", systemImage: "tray.and.arrow.down")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(store.theme.color)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            }
            .navigationTitle("Import Apollo Backup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Cancel") { dismiss() }
            }
        }
    }
}

// MARK: Podcasts

struct PodcastsView: View {
    @EnvironmentObject private var player: AudioPlayer
    @State private var query = ""
    @State private var results: [Podcast] = []
    @State private var searching = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            List {
                if searching {
                    HStack { ProgressView(); Text("Searching…") }
                }
                if let message = message {
                    Text(message).font(.subheadline).foregroundColor(.secondary)
                }
                ForEach(results) { podcast in
                    NavigationLink {
                        PodcastEpisodesView(podcast: podcast)
                    } label: {
                        HStack(spacing: 12) {
                            ArtworkView(track: nil, artworkURL: podcast.artworkURL, size: 52)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(podcast.title).lineLimit(2)
                                Text(podcast.author)
                                    .font(.caption).foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(NocturneDesign.background)
            .navigationTitle("Podcasts")
            .searchable(text: $query, prompt: "Podcast name")
            .onSubmit(of: .search) { Task { await search() } }
            .overlay {
                if results.isEmpty && !searching && message == nil {
                    VStack(spacing: 8) {
                        Text("Podcasts")
                            .font(NocturneDesign.displayFont(.title2))
                        Text("Search for a podcast. Full episodes stream from its own feed.")
                            .font(.subheadline).foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(32)
                }
            }
        }
    }

    private func search() async {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        searching = true
        message = nil
        do {
            results = try await CatalogService.searchPodcasts(term: term)
            if results.isEmpty { message = "No podcasts found for “\(term)”." }
        } catch {
            results = []
            message = "Search failed. Check your connection and try again."
        }
        searching = false
    }
}

struct PodcastEpisodesView: View {
    var podcast: Podcast
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.openURL) private var openURL
    @State private var episodes: [Track] = []
    @State private var loading = true
    @State private var message: String?

    var body: some View {
        List {
            if loading {
                HStack { ProgressView(); Text("Loading episodes…") }
            }
            if let message = message {
                Text(message).font(.subheadline).foregroundColor(.secondary)
            }
            ForEach(Array(episodes.enumerated()), id: \.element.id) { index, episode in
                Button {
                    handleTrackTap(episode, in: episodes, index: index,
                                   player: player, openURL: openURL)
                } label: {
                    TrackRow(track: episode,
                             isCurrent: player.currentTrack?.id == episode.id,
                             isPlaying: player.isPlaying)
                }
            }
        }
        .navigationTitle(podcast.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            do {
                episodes = try await CatalogService.episodes(for: podcast)
                if episodes.isEmpty { message = "No playable episodes in this feed." }
            } catch {
                message = "Could not load this podcast feed."
            }
            loading = false
        }
    }
}
