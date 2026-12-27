import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var player: AudioPlayer
    @State private var backgroundItem: PhotosPickerItem?
    @State private var showingRestorePicker = false
    @State private var restoreMessage: String?
    @State private var showingEQ = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        Image("NocturneLogo")
                            .resizable()
                            .scaledToFill()
                            .frame(width: 52, height: 52)
                            .clipShape(RoundedRectangle(
                                cornerRadius: NocturneDesign.radiusMedium))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Nocturne Music")
                                .font(NocturneDesign.displayFont(.title3))
                            Text("A personal music player. Your files, previews and podcasts in one place.")
                                .font(.caption).foregroundColor(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 4)
                }

                Section("Player style") {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())],
                              spacing: 12) {
                        ForEach(PlayerStyle.allCases) { style in
                            Button {
                                store.playerStyle = style
                            } label: {
                                StylePreviewCard(style: style,
                                                 selected: store.playerStyle == style)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("Accent colour") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5),
                              spacing: 12) {
                        ForEach(ThemeCatalog.all) { theme in
                            Button {
                                store.themeIndex = theme.index
                            } label: {
                                VStack(spacing: 4) {
                                    Circle()
                                        .fill(theme.color)
                                        .frame(width: 38, height: 38)
                                        .overlay(Circle().stroke(
                                            store.themeIndex == theme.index
                                                ? Color.primary : Color.clear,
                                            lineWidth: 2.5))
                                    Text(theme.name).font(.caption2)
                                        .foregroundColor(.primary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("Appearance") {
                    Picker("Mode", selection: $store.appearance) {
                        ForEach(AppearanceMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    Toggle("Liquid Glass", isOn: $store.liquidGlassEnabled)
                    Text("Glass on the mini-player and player controls only. Turn it off for flat surfaces everywhere.")
                        .font(.caption).foregroundColor(.secondary)
                    Toggle("Holiday snow", isOn: $store.snowEnabled)
                    PhotosPicker(selection: $backgroundItem, matching: .images) {
                        Label("Custom Background Picture", systemImage: "photo")
                    }
                    if store.customBackgroundImage != nil {
                        Button("Remove Background Picture", role: .destructive) {
                            store.clearCustomBackground()
                        }
                    }
                }

                Section("App Icon") {
                    HStack(spacing: 16) {
                        iconButton(name: "Default", alternateName: nil,
                                   systemImage: "waveform.circle.fill")
                        iconButton(name: "Vinyl", alternateName: "VinylIcon",
                                   systemImage: "opticaldisc.fill")
                        iconButton(name: "Retro", alternateName: "RetroIcon",
                                   systemImage: "ipod")
                    }
                    .padding(.vertical, 4)
                }

                Section("Sound") {
                    Button {
                        showingEQ = true
                    } label: {
                        Label("10-Band Equalizer (\(player.eqPresetName))",
                              systemImage: "slider.vertical.3")
                    }
                    Toggle("Endless Music", isOn: $player.endlessEnabled)
                    Toggle("Smart Shuffle", isOn: $player.smartShuffleEnabled)
                    Text("Local files always play at their original quality. Streams play at the quality the source provides.")
                        .font(.caption).foregroundColor(.secondary)
                }

                Section("Playback & Ads") {
                    Toggle("Prefer ad-free playback (artwork)",
                           isOn: $player.preferArtworkPlayback)
                    Text("Where a song offers both, Nocturne plays the ad-free official preview/podcast stream with artwork instead of the YouTube video, and the player opens in Artwork view. Songs that only exist as a YouTube link still use the embed.")
                        .font(.caption).foregroundColor(.secondary)
                    Toggle("Play full songs in app (YouTube embed)",
                           isOn: $player.youtubeEmbedEnabled)
                    Text("Songs with an exact YouTube link play the full official video inside Nocturne via YouTube's own player. Any ads in that player are YouTube's — they can't be removed by Nocturne. Local files, downloaded episodes and previews are always ad-free. Background/lock-screen playback of embeds is restricted by YouTube and may pause; use Picture-in-Picture from the video controls to keep an embed playing over other apps. Off = tapping opens YouTube instead.")
                        .font(.caption).foregroundColor(.secondary)
                    Toggle("Live Activity", isOn: $store.liveActivityEnabled)
                    Text("Now-playing Live Activity and Dynamic Island, plus home/lock-screen widgets (add them from the Home Screen widget gallery: Nocturne).")
                        .font(.caption).foregroundColor(.secondary)
                }
                .onChange(of: store.liveActivityEnabled) { _, enabled in
                    if !enabled {
                        LiveActivityManager.shared.end()
                    } else if let track = player.currentTrack {
                        LiveActivityManager.shared.sync(
                            track: track, isPlaying: player.isPlaying,
                            currentTime: player.currentTime,
                            duration: player.duration)
                    }
                }

                ConnectionsSection()

                Section("Downloads") {
                    Text("Podcast episodes and direct audio-file links you own can be downloaded for offline playback — long-press a track and choose 'Download', or use the download button in the player. Catalogue, YouTube, Spotify and Apple Music songs can't be downloaded; they play via preview or YouTube's official player instead. Downloaded episodes play ad-free, offline and in the background.")
                        .font(.caption).foregroundColor(.secondary)
                    if let downloadMessage = store.downloadMessage {
                        Text(downloadMessage).font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                Section("Backup & Restore") {
                    ShareLink(item: store.backupFileURL()) {
                        Label("Export Library Backup", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        showingRestorePicker = true
                    } label: {
                        Label("Restore from Backup", systemImage: "square.and.arrow.down")
                    }
                    Text("Backup covers playlists, favourites, history and settings data. Audio files themselves stay in the app folder and are not inside the backup.")
                        .font(.caption).foregroundColor(.secondary)
                    if let restoreMessage = restoreMessage {
                        Text(restoreMessage).font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                Section("About") {
                    LabeledContent("App", value: "Nocturne Music")
                    LabeledContent("Version", value: "1.0")
                    Text("Built for personal use. Music comes from files you import, official Apple catalogue previews, podcast feeds, and full official videos through YouTube's embed player. Nothing is downloaded or stream-ripped from YouTube.")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            .scrollContentBackground(.hidden)
            .background(NocturneDesign.background)
            .navigationTitle("Settings")
            .sheet(isPresented: $showingEQ) {
                EQView()
                    .environmentObject(store)
                    .environmentObject(player)
            }
            .sheet(isPresented: $showingRestorePicker) {
                GenericDocumentPicker(contentTypes: [.json]) { urls in
                    guard let url = urls.first else { return }
                    restoreMessage = store.restoreBackup(from: url)
                        ? "Backup restored."
                        : "That file is not a valid Nocturne Music backup."
                }
            }
            .onChange(of: backgroundItem) { _, item in
                guard let item = item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        store.setCustomBackground(imageData: data)
                    }
                }
            }
        }
    }

    private func iconButton(name: String, alternateName: String?,
                            systemImage: String) -> some View {
        Button {
            UIApplication.shared.setAlternateIconName(alternateName) { _ in }
        } label: {
            VStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 28))
                    .foregroundColor(store.theme.color)
                    .frame(width: 64, height: 64)
                    .background(NocturneDesign.surface, in: Circle())
                    .overlay(Circle().stroke(NocturneDesign.hairline,
                                             lineWidth: 1))
                Text(name).font(.caption).foregroundColor(.primary)
            }
        }
        .buttonStyle(.plain)
    }
}

struct StylePreviewCard: View {
    var style: PlayerStyle
    var selected: Bool
    @EnvironmentObject private var store: LibraryStore

    var body: some View {
        VStack(spacing: 8) {
            preview
                .frame(height: 74)
            Text(style.rawValue).font(.subheadline.bold())
                .foregroundColor(.primary)
            Text(style.blurb).font(.caption2)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .flatSurface()
        .overlay(RoundedRectangle(cornerRadius: NocturneDesign.radiusMedium)
            .stroke(selected ? store.theme.color : Color.clear, lineWidth: 1.5))
    }

    @ViewBuilder
    private var preview: some View {
        switch style {
        case .bold:
            RoundedRectangle(cornerRadius: NocturneDesign.radiusMedium)
                .fill(NocturneDesign.ink)
                .overlay(Image(systemName: "moon.fill")
                    .font(.title).foregroundColor(store.theme.color))
                .frame(width: 74, height: 74)
        case .standard:
            VStack(spacing: 6) {
                RoundedRectangle(cornerRadius: NocturneDesign.radiusSmall)
                    .fill(store.theme.color.opacity(0.35))
                    .frame(width: 52, height: 40)
                Capsule().fill(Color.secondary.opacity(0.4))
                    .frame(width: 64, height: 8)
            }
            .padding(8)
            .background(NocturneDesign.surface)
            .clipShape(RoundedRectangle(cornerRadius: NocturneDesign.radiusMedium))
        case .material:
            ZStack {
                Circle().fill(NocturneDesign.ink).frame(width: 70, height: 70)
                Image(systemName: "play.fill")
                    .font(.title2).foregroundColor(store.theme.color)
            }
        case .vinyl:
            ZStack {
                Circle().fill(Color.black).frame(width: 72, height: 72)
                Circle().fill(store.theme.color).frame(width: 34, height: 34)
                Circle().fill(Color.white).frame(width: 6, height: 6)
            }
        case .retro:
            VStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color(red: 0.92, green: 0.95, blue: 0.9))
                    .frame(width: 52, height: 30)
                Circle().stroke(Color.gray, lineWidth: 5)
                    .frame(width: 30, height: 30)
            }
            .padding(7)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: NocturneDesign.radiusMedium))
        }
    }
}
