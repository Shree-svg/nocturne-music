import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingPlayer = false
    @State private var selectedTab = 0

    var body: some View {
        ZStack {
            TabView(selection: $selectedTab) {
                HomeView()
                    .tabItem { Label("Home", systemImage: "house") }
                    .tag(0)
                SearchView()
                    .tabItem { Label("Search", systemImage: "magnifyingglass") }
                    .tag(1)
                LibraryView()
                    .tabItem { Label("Library", systemImage: "music.note.list") }
                    .tag(2)
                PodcastsView()
                    .tabItem { Label("Podcasts", systemImage: "mic") }
                    .tag(3)
                SettingsView()
                    .tabItem { Label("Settings", systemImage: "gearshape") }
                    .tag(4)
            }
            .tint(store.theme.color)
            .safeAreaInset(edge: .bottom) {
                if player.currentTrack != nil {
                    MiniPlayerView { showingPlayer = true }
                        .padding(.bottom, 4)
                }
            }

            // Hidden host keeping the YouTube embed web view alive
            // while the visible player sheet is closed.
            YouTubeEmbedHostView(controller: player.embedController,
                                 isBackgroundHost: true)
                .frame(width: 2, height: 2)
                .opacity(0.01)
                .allowsHitTesting(false)

            if store.snowEnabled {
                SnowView()
            }
        }
        .preferredColorScheme(colorScheme)
        .sheet(isPresented: $showingPlayer) {
            PlayerView()
                .environmentObject(store)
                .environmentObject(player)
        }
        .onChange(of: showingPlayer) { _, showing in
            if !showing {
                // Player sheet closed: hand the embed web view back
                // to the hidden background host so playback continues.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    player.embedController.detachToBackground()
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                player.handleBackground()
            }
            if phase == .active {
                Task { await store.syncPendingYouTube() }
                consumeWidgetCommand()
            }
        }
        .onOpenURL { url in
            handleDeepLink(url)
        }
        .onReceive(NotificationCenter.default.publisher(
            for: Notification.Name("nocturne.widgetCommand"))) { note in
            if let command = note.userInfo?["command"] as? String {
                // Clear the stored copy so it is not replayed.
                _ = NocturneShared.consumeFreshCommand()
                runWidgetCommand(command)
            }
        }
        .onAppear {
            Task { await store.syncPendingYouTube() }
            LiveActivityManager.shared.publishLibrary(
                playlists: store.playlists, history: store.history)
            consumeWidgetCommand()
            player.onPlayTrack = { track in
                store.recordHistory(track)
                if player.smartShuffleEnabled {
                    Task { await smartShuffleInsert(after: track) }
                }
            }
            player.onNeedMoreTracks = { track in
                Task { await endlessContinue(after: track) }
            }
        }
    }

    /// nocturne:// deep links, routed by host. The Spotify OAuth
    /// callback (nocturne://spotify-callback) is handled by
    /// ASWebAuthenticationSession and deliberately ignored here.
    private func handleDeepLink(_ url: URL) {
        guard url.scheme == "nocturne" else { return }
        switch url.host {
        case "playlist":
            let raw = url.path.trimmingCharacters(
                in: CharacterSet(charactersIn: "/"))
            let id = raw.removingPercentEncoding ?? raw
            selectedTab = 2
            store.pendingDeepLinkPlaylistID = id
        case "nowplaying":
            if player.currentTrack != nil { showingPlayer = true }
        case "library", "recent", "favourites":
            selectedTab = 2
        case "home":
            selectedTab = 0
        default:
            break
        }
    }

    private func consumeWidgetCommand() {
        if let command = NocturneShared.consumeFreshCommand() {
            runWidgetCommand(command)
        }
    }

    /// Commands from interactive widgets, Live Activity buttons and
    /// (once enabled) CarPlay.
    private func runWidgetCommand(_ command: String) {
        switch command {
        case "togglePlayPause":
            player.togglePlayPause()
        case "nextTrack":
            player.next()
        case "previousTrack":
            player.previous()
        default:
            if command.hasPrefix("playPlaylist:") {
                let id = String(command.dropFirst("playPlaylist:".count))
                if let playlist = store.playlists.first(where: { $0.id == id }),
                   !playlist.tracks.isEmpty {
                    player.play(tracks: playlist.tracks, startIndex: 0)
                }
            } else if command.hasPrefix("playRecent:") {
                let id = String(command.dropFirst("playRecent:".count))
                if let index = store.history.firstIndex(where: { $0.id == id }) {
                    player.play(tracks: store.history, startIndex: index)
                }
            }
        }
    }

    private var colorScheme: ColorScheme? {
        switch store.appearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    /// Related tracks: catalogue previews by the same artist first,
    /// then local files by that artist.
    private func relatedTracks(after track: Track) async -> [Track] {
        var related: [Track] = []
        if !track.artist.isEmpty,
           let results = try? await CatalogService.searchSongs(term: track.artist) {
            related.append(contentsOf: results)
        }
        related.append(contentsOf: store.localTracks.filter {
            $0.artist == track.artist && $0.id != track.id
        })
        if related.isEmpty {
            related = store.localTracks.filter { $0.id != track.id }
        }
        return related
    }

    private func endlessContinue(after track: Track) async {
        let related = await relatedTracks(after: track)
        player.appendAndPlayNext(Array(related.prefix(10)))
    }

    private func smartShuffleInsert(after track: Track) async {
        let related = await relatedTracks(after: track)
        player.insertSmartShuffle(Array(related.prefix(6)))
    }
}
