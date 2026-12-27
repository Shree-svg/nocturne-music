import SwiftUI
import UIKit
import WidgetKit
import AppIntents
#if canImport(ActivityKit)
import ActivityKit
#endif

// Nocturne home/lock-screen widgets + Live Activity.
// Flat ink and amber, matching the app; colour comes from artwork.
private let widgetInk = Color(red: 0.05, green: 0.045, blue: 0.04)
private let widgetSurface = Color(red: 0.10, green: 0.09, blue: 0.085)
private let widgetAmber = Color(red: 0.85, green: 0.55, blue: 0.16)
// Data arrives through the App Group snapshots written by the app
// (SharedWidgetData.swift, compiled into both targets). Interactive
// buttons use AudioPlaybackIntents, which run in the app process.

@main
struct NocturneWidgetBundle: WidgetBundle {
    var body: some Widget {
        NowPlayingWidget()
        PlaylistsWidget()
        LockScreenWidget()
        #if canImport(ActivityKit)
        NocturneLiveActivity()
        #endif
    }
}

// MARK: - Shared entry / provider

struct NocturneEntry: TimelineEntry {
    var date: Date
    var nowPlaying: WidgetTrackSnapshot?
    var playlists: [WidgetPlaylistSnapshot]
    var recent: [WidgetTrackSnapshot]
}

struct NocturneProvider: TimelineProvider {
    func placeholder(in context: Context) -> NocturneEntry {
        NocturneEntry(date: Date(),
                      nowPlaying: .placeholder,
                      playlists: [WidgetPlaylistSnapshot(
                        id: "placeholder", name: "Your Playlist",
                        trackCount: 0, artworkURL: nil)],
                      recent: [])
    }

    func getSnapshot(in context: Context,
                     completion: @escaping (NocturneEntry) -> Void) {
        completion(currentEntry())
    }

    func getTimeline(in context: Context,
                     completion: @escaping (Timeline<NocturneEntry>) -> Void) {
        // The app reloads timelines on every playback/library change;
        // the periodic refresh is just a safety net.
        let next = Date().addingTimeInterval(30 * 60)
        completion(Timeline(entries: [currentEntry()], policy: .after(next)))
    }

    private func currentEntry() -> NocturneEntry {
        NocturneEntry(date: Date(),
                      nowPlaying: NocturneShared.readNowPlaying(),
                      playlists: NocturneShared.readPlaylists(),
                      recent: NocturneShared.readRecent())
    }
}

// MARK: - Artwork

struct WidgetArtwork: View {
    var snapshot: WidgetTrackSnapshot?
    var size: CGFloat
    var cornerRadius: CGFloat = 10

    var body: some View {
        Group {
            if let data = snapshot?.artworkData,
               let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let urlString = snapshot?.artworkURL,
                      let url = URL(string: urlString) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }

    private var placeholder: some View {
        ZStack {
            widgetSurface
            Image(systemName: "moon.fill")
                .foregroundColor(widgetAmber)
                .font(.system(size: size * 0.36))
        }
    }
}

private var widgetBackground: some View {
    widgetInk
}

// MARK: - Now Playing widget (small / medium, interactive)

struct NowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NocturneNowPlaying",
                            provider: NocturneProvider()) { entry in
            NowPlayingWidgetView(entry: entry)
                .containerBackground(for: .widget) { widgetBackground }
        }
        .configurationDisplayName("Now Playing")
        .description("Current track with play/pause and next controls.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct NowPlayingWidgetView: View {
    var entry: NocturneEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let track = entry.nowPlaying ?? .placeholder
        Group {
            if family == .systemSmall {
                VStack(alignment: .leading, spacing: 8) {
                    WidgetArtwork(snapshot: track, size: 56)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(track.title).font(.subheadline.bold())
                            .lineLimit(1).foregroundColor(.white)
                        Text(track.artist).font(.caption)
                            .lineLimit(1).foregroundColor(.white.opacity(0.7))
                    }
                    HStack(spacing: 14) {
                        playPauseButton(isPlaying: track.isPlaying)
                        nextButton
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity,
                       alignment: .leading)
            } else {
                HStack(spacing: 14) {
                    WidgetArtwork(snapshot: track, size: 92, cornerRadius: 10)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(track.title)
                            .font(.system(.headline, design: .serif)
                                .weight(.semibold))
                            .lineLimit(2).foregroundColor(.white)
                        Text(track.artist).font(.subheadline)
                            .lineLimit(1).foregroundColor(.white.opacity(0.7))
                        Spacer(minLength: 2)
                        HStack(spacing: 18) {
                            previousButton
                            playPauseButton(isPlaying: track.isPlaying)
                            nextButton
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity,
                       alignment: .leading)
            }
        }
        .widgetURL(URL(string: "nocturne://nowplaying"))
    }

    private func playPauseButton(isPlaying: Bool) -> some View {
        Button(intent: TogglePlayPauseIntent()) {
            Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                .font(.system(size: 30))
                .foregroundColor(widgetAmber)
        }
        .buttonStyle(.plain)
    }

    private var nextButton: some View {
        Button(intent: NextTrackIntent()) {
            Image(systemName: "forward.fill")
                .font(.system(size: 20))
                .foregroundColor(.white)
        }
        .buttonStyle(.plain)
    }

    private var previousButton: some View {
        Button(intent: PreviousTrackIntent()) {
            Image(systemName: "backward.fill")
                .font(.system(size: 20))
                .foregroundColor(.white)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Playlists shortcut widget (medium)

struct PlaylistsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NocturnePlaylists",
                            provider: NocturneProvider()) { entry in
            PlaylistsWidgetView(entry: entry)
                .containerBackground(for: .widget) { widgetBackground }
        }
        .configurationDisplayName("Playlists")
        .description("Jump straight into your Nocturne playlists.")
        .supportedFamilies([.systemMedium])
    }
}

struct PlaylistsWidgetView: View {
    var entry: NocturneEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "moon.fill")
                    .foregroundColor(widgetAmber)
                Text("Playlists")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
            }
            if entry.playlists.isEmpty {
                Text("Open Nocturne once and your playlists will appear here.")
                    .font(.caption).foregroundColor(.white.opacity(0.7))
                Spacer(minLength: 0)
            } else {
                ForEach(Array(entry.playlists.prefix(3))) { playlist in
                    Link(destination: playlist.deepLink
                         ?? URL(string: "nocturne://library")!) {
                        HStack(spacing: 10) {
                            Image(systemName: "music.note.list")
                                .foregroundColor(widgetAmber)
                            Text(playlist.name)
                                .font(.subheadline).foregroundColor(.white)
                                .lineLimit(1)
                            Spacer()
                            Text("\(playlist.trackCount)")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.6))
                        }
                        .padding(.vertical, 5)
                        .padding(.horizontal, 10)
                        .background(widgetSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: .topLeading)
    }
}

// MARK: - Lock Screen accessory widget

struct LockScreenWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NocturneLockScreen",
                            provider: NocturneProvider()) { entry in
            LockScreenWidgetView(entry: entry)
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Now Playing (Lock Screen)")
        .description("Current track on the Lock Screen.")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular])
    }
}

struct LockScreenWidgetView: View {
    var entry: NocturneEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let track = entry.nowPlaying ?? .placeholder
        Group {
            if family == .accessoryCircular {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: track.isPlaying
                          ? "pause.fill" : "play.fill")
                        .font(.title3)
                }
            } else {
                HStack(spacing: 8) {
                    Image(systemName: track.isPlaying
                          ? "waveform" : "moon.fill")
                    VStack(alignment: .leading, spacing: 0) {
                        Text(track.title).font(.headline).lineLimit(1)
                        Text(track.artist).font(.caption).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .widgetURL(URL(string: "nocturne://nowplaying"))
    }
}

// MARK: - Live Activity / Dynamic Island

#if canImport(ActivityKit)
struct NocturneLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NocturneActivityAttributes.self) { context in
            // Lock Screen / banner presentation.
            HStack(spacing: 12) {
                liveArtwork(urlString: context.state.artworkURL, size: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.state.title)
                        .font(.headline).lineLimit(1)
                    Text(context.state.artist)
                        .font(.subheadline).foregroundColor(.secondary)
                        .lineLimit(1)
                    progressBar(state: context.state)
                }
                Spacer(minLength: 0)
                Button(intent: TogglePlayPauseIntent()) {
                    Image(systemName: context.state.isPlaying
                          ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 34))
                }
                .buttonStyle(.plain)
                Button(intent: NextTrackIntent()) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 20))
                }
                .buttonStyle(.plain)
            }
            .padding(14)
            .activityBackgroundTint(widgetInk)
            .activitySystemActionForegroundColor(widgetAmber)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    liveArtwork(urlString: context.state.artworkURL, size: 44)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 1) {
                        Text(context.state.title)
                            .font(.subheadline.bold()).lineLimit(1)
                        Text(context.state.artist)
                            .font(.caption).foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Button(intent: TogglePlayPauseIntent()) {
                        Image(systemName: context.state.isPlaying
                              ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 30))
                            .foregroundColor(widgetAmber)
                    }
                    .buttonStyle(.plain)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 16) {
                        progressBar(state: context.state)
                        Button(intent: NextTrackIntent()) {
                            Image(systemName: "forward.fill")
                        }
                        .buttonStyle(.plain)
                    }
                }
            } compactLeading: {
                liveArtwork(urlString: context.state.artworkURL, size: 22)
            } compactTrailing: {
                Image(systemName: context.state.isPlaying
                      ? "waveform" : "pause.fill")
                    .foregroundColor(widgetAmber)
            } minimal: {
                Image(systemName: "moon.fill")
                    .foregroundColor(widgetAmber)
            }
            .widgetURL(URL(string: "nocturne://nowplaying"))
            .keylineTint(widgetAmber)
        }
    }

    private func liveArtwork(urlString: String?, size: CGFloat) -> some View {
        Group {
            if let urlString = urlString, let url = URL(string: urlString) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        livePlaceholder(size: size)
                    }
                }
            } else {
                livePlaceholder(size: size)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22))
    }

    private func livePlaceholder(size: CGFloat) -> some View {
        ZStack {
            widgetSurface
            Image(systemName: "moon.fill")
                .foregroundColor(widgetAmber)
                .font(.system(size: size * 0.45))
        }
    }

    @ViewBuilder
    private func progressBar(
        state: NocturneActivityAttributes.ContentState) -> some View {
        if state.duration > 0 {
            if state.isPlaying {
                ProgressView(
                    timerInterval: state.startedAt
                        ... state.startedAt.addingTimeInterval(state.duration),
                    countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .progressViewStyle(.linear)
                .tint(widgetAmber)
            } else {
                ProgressView(value: min(state.elapsed, state.duration),
                             total: state.duration)
                    .progressViewStyle(.linear)
                    .tint(widgetAmber)
            }
        }
    }
}
#endif
