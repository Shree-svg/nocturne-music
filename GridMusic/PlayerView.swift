import SwiftUI

struct MiniPlayerView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var player: AudioPlayer
    var onTap: () -> Void

    var body: some View {
        if let track = player.currentTrack {
            HStack(spacing: 12) {
                ArtworkView(track: track, size: 44, cornerRadius: NocturneDesign.radiusSmall)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title).font(.subheadline.bold()).lineLimit(1)
                    Text(track.artist.isEmpty ? track.sourceLabel : track.artist)
                        .font(.caption).foregroundColor(.secondary).lineLimit(1)
                }
                Spacer()
                Button {
                    player.togglePlayPause()
                } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3)
                        .frame(width: 42, height: 42)
                        .liquidGlassCircle(interactive: true, tint: store.theme.color)
                }
                .buttonStyle(.plain)
                Button {
                    player.next()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.title3)
                        .frame(width: 42, height: 42)
                        .liquidGlassCircle(interactive: true)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .liquidGlass(cornerRadius: NocturneDesign.radiusChrome,
                         interactive: true)
            .padding(.horizontal, 10)
            .onTapGesture { onTap() }
            .foregroundColor(.primary)
            .tint(store.theme.color)
        }
    }
}

struct PlayerView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.dismiss) private var dismiss
    @State private var showingLyrics = false
    @State private var showingQueue = false
    @State private var showingEQ = false
    @State private var scrubbing = false
    @State private var scrubValue: Double = 0
    @State private var retroSelection: Int = 0
    @State private var showEmbedVideo = true
    @Environment(\.openURL) private var openURL

    static let retroBodyColors: [Color] = [
        .white, .black, .gray, Color(red: 0.85, green: 0.15, blue: 0.2),
        Color(red: 0.95, green: 0.5, blue: 0.1), Color(red: 0.95, green: 0.8, blue: 0.15),
        Color(red: 0.2, green: 0.75, blue: 0.35), Color(red: 0.1, green: 0.6, blue: 0.6),
        Color(red: 0.15, green: 0.45, blue: 0.95), Color(red: 0.35, green: 0.25, blue: 0.85),
        Color(red: 0.85, green: 0.3, blue: 0.65), Color(red: 0.95, green: 0.65, blue: 0.75),
        Color(red: 0.55, green: 0.35, blue: 0.2), Color(red: 0.12, green: 0.2, blue: 0.4)
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                background
                if let track = player.currentTrack {
                    ScrollView {
                        VStack(spacing: 18) {
                            if showingLyrics {
                                LyricsView(track: track)
                                    .frame(minHeight: 360)
                                    .padding(16)
                                    .flatSurface(
                                        cornerRadius: NocturneDesign.radiusLarge)
                            } else if player.usingEmbed && showEmbedVideo {
                                embedVideo(track)
                            } else {
                                artworkWithPlayControl(track)
                            }
                            if player.usingEmbed {
                                embedControls(track)
                            }
                            titleBlock(track)
                            seekBar
                                .padding(.horizontal, 20)
                            controls
                            secondaryControls(track)
                        }
                        .padding()
                    }
                } else {
                    Text("Nothing playing")
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle(store.playerStyle.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach(PlayerStyle.allCases) { style in
                            Button {
                                store.playerStyle = style
                            } label: {
                                Label(style.rawValue,
                                      systemImage: store.playerStyle == style
                                        ? "checkmark" : "circle")
                            }
                        }
                    } label: {
                        Label("Player Style", systemImage: "paintpalette")
                    }
                }
            }
            .sheet(isPresented: $showingQueue) {
                QueueView()
                    .environmentObject(store)
                    .environmentObject(player)
            }
            .sheet(isPresented: $showingEQ) {
                EQView()
                    .environmentObject(store)
                    .environmentObject(player)
            }
        }
        .tint(store.theme.color)
        .onAppear {
            retroSelection = player.currentIndex
            if player.preferArtworkPlayback { showEmbedVideo = false }
        }
    }

    private var background: some View {
        Group {
            if let image = store.customBackgroundImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .overlay(Color.black.opacity(0.35))
                    .ignoresSafeArea()
            } else {
                NocturneDesign.background.ignoresSafeArea()
            }
        }
    }

    // MARK: Styles

    /// Artwork with a visible play/pause control. Tapping the
    /// artwork itself also toggles playback, for embed and local
    /// tracks alike.
    private func artworkWithPlayControl(_ track: Track) -> some View {
        ZStack(alignment: .bottomTrailing) {
            styleArtwork(track)
                .contentShape(Rectangle())
                .onTapGesture { player.togglePlayPause() }
            Button {
                player.togglePlayPause()
            } label: {
                Image(systemName: player.isPlaying
                      ? "pause.fill" : "play.fill")
                    .font(.title3.bold())
                    .foregroundColor(NocturneDesign.ink)
                    .frame(width: 54, height: 54)
                    .background(store.theme.color)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(10)
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
        }
    }

    @ViewBuilder
    private func styleArtwork(_ track: Track) -> some View {
        switch store.playerStyle {
        case .bold:
            ArtworkView(track: track, size: 320,
                        cornerRadius: NocturneDesign.radiusLarge)
                .gesture(
                    DragGesture(minimumDistance: 40)
                        .onEnded { value in
                            if value.translation.width < -50 {
                                player.next()
                            } else if value.translation.width > 50 {
                                player.previous()
                            } else if value.translation.height > 80 {
                                dismiss()
                            }
                        }
                )
                .onLongPressGesture { store.toggleFavourite(track) }
        case .standard:
            VStack(spacing: 12) {
                ArtworkView(track: track, size: 280,
                            cornerRadius: NocturneDesign.radiusLarge)
                Text(track.sourceLabel)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        case .material:
            ZStack {
                Circle()
                    .fill(NocturneDesign.ink)
                    .frame(width: 300, height: 300)
                ArtworkView(track: track, size: 220, cornerRadius: 110)
            }
        case .vinyl:
            VinylView(track: track, isPlaying: player.isPlaying)
        case .retro:
            retroView(track)
        }
    }

    private func retroView(_ track: Track) -> some View {
        let bodyColor = Self.retroBodyColors[
            min(max(0, store.retroBodyIndex), Self.retroBodyColors.count - 1)]
        return VStack(spacing: 16) {
            retroScreen
            retroWheel(bodyColor: bodyColor)
            retroOptions
        }
        .padding(20)
        .background(bodyColor)
        .clipShape(RoundedRectangle(cornerRadius: NocturneDesign.radiusChrome))
    }

    private var retroScreen: some View {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Nocturne").font(.caption.bold())
                    Spacer()
                    Image(systemName: player.isPlaying ? "play.fill" : "pause.fill")
                        .font(.caption)
                }
                Divider()
                ForEach(retroVisibleIndices, id: \.self) { index in
                    let item = player.queue[index]
                    HStack(spacing: 6) {
                        Text(item.title).lineLimit(1)
                        Spacer()
                        if index == player.currentIndex {
                            Image(systemName: "speaker.wave.2.fill").font(.caption)
                        }
                    }
                    .font(.subheadline)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(retroRowBackground(index))
                    .foregroundColor(retroRowForeground(index))
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                Spacer(minLength: 0)
                Text("\(formatTime(player.currentTime)) / \(formatTime(player.duration))")
                    .font(.caption.monospacedDigit())
            }
            .padding(12)
            .frame(width: 260, height: 200, alignment: .topLeading)
            .background(retroScreenBackground)
            .foregroundColor(retroScreenForeground)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8)
                .stroke(Color.black.opacity(0.25), lineWidth: 1))

    }

    // Click wheel: drag vertically to scroll, centre to play selection.
    private func retroWheel(bodyColor: Color) -> some View {
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.92))
                    .frame(width: 200, height: 200)
                VStack {
                    Text("MENU").font(.caption.bold()).foregroundColor(.gray)
                    Spacer()
                    HStack {
                        Button { player.previous() } label: {
                            Image(systemName: "backward.fill").foregroundColor(.gray)
                        }
                        Spacer()
                        Button { player.next() } label: {
                            Image(systemName: "forward.fill").foregroundColor(.gray)
                        }
                    }
                    .padding(.horizontal, 18)
                    Spacer()
                    Button { player.togglePlayPause() } label: {
                        Image(systemName: "playpause.fill").foregroundColor(.gray)
                    }
                }
                .frame(width: 190, height: 180)
                Button {
                    if retroSelection >= 0 && retroSelection < player.queue.count {
                        player.play(tracks: player.queue, startIndex: retroSelection)
                    }
                } label: {
                    Circle()
                        .fill(bodyColor)
                        .frame(width: 74, height: 74)
                        .overlay(Circle().stroke(Color.black.opacity(0.15)))
                }
            }
            .gesture(
                DragGesture(minimumDistance: 12)
                    .onChanged { value in
                        let steps = Int(value.translation.height / 28)
                        let target = player.currentIndex + steps
                        retroSelection = min(max(0, target),
                                             max(0, player.queue.count - 1))
                    }
            )

    }

    // Body colour + screen theme
    private var retroOptions: some View {
        VStack(spacing: 16) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(Self.retroBodyColors.enumerated()),
                            id: \.offset) { index, color in
                        Button {
                            store.retroBodyIndex = index
                        } label: {
                            Circle()
                                .fill(color)
                                .frame(width: 26, height: 26)
                                .overlay(Circle().stroke(
                                    store.retroBodyIndex == index
                                        ? store.theme.color : Color.gray.opacity(0.4),
                                    lineWidth: 2))
                        }
                    }
                }
                .padding(.horizontal, 4)
            }
            Toggle("Dark screen", isOn: $store.retroDarkScreen)
                .font(.subheadline)
        }
    }

    private func retroRowBackground(_ index: Int) -> Color {
        index == retroSelection ? store.theme.color : Color.clear
    }

    private func retroRowForeground(_ index: Int) -> Color {
        if index == retroSelection { return Color.white }
        return store.retroDarkScreen ? Color.white : Color.black
    }

    private var retroScreenBackground: Color {
        store.retroDarkScreen
            ? Color.black
            : Color(red: 0.92, green: 0.95, blue: 0.9)
    }

    private var retroScreenForeground: Color {
        store.retroDarkScreen ? Color.white : Color.black
    }

    private var retroVisibleIndices: [Int] {
        guard !player.queue.isEmpty else { return [] }
        let start = min(max(0, retroSelection - 2), max(0, player.queue.count - 5))
        let end = min(player.queue.count, start + 5)
        return Array(start..<end)
    }

    // MARK: Shared controls

    /// Full official video via YouTube's embed player (16:9).
    private func embedVideo(_ track: Track) -> some View {
        YouTubeEmbedHostView(controller: player.embedController)
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: NocturneDesign.radiusLarge))
    }

    private func embedControls(_ track: Track) -> some View {
        VStack(spacing: 8) {
            Picker("View", selection: $showEmbedVideo) {
                Text("Video").tag(true)
                Text("Artwork").tag(false)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 260)
            if let error = player.embedError {
                Text(error)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                if let url = track.metadataOpenURL {
                    Button {
                        openURL(url)
                    } label: {
                        Label("Open in YouTube",
                              systemImage: "arrow.up.forward.app")
                    }
                    .buttonStyle(.bordered)
                }
            } else {
                Text("Full song via YouTube's official player. Ads are YouTube's and can't be removed — switch to Artwork, or turn on 'Prefer ad-free playback' in Settings. Background audio for embeds is restricted by YouTube; use Picture-in-Picture from the video controls to keep it playing over other apps.")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 16)
    }

    private func titleBlock(_ track: Track) -> some View {
        VStack(spacing: 4) {
            Text(track.title)
                .font(NocturneDesign.displayFont(.title2))
                .multilineTextAlignment(.center)
                .lineLimit(2)
            Text(track.artist.isEmpty ? track.sourceLabel : track.artist)
                .font(.subheadline)
                .foregroundColor(.secondary)
                .lineLimit(1)
            if player.usingEmbed {
                Text("Full song, via YouTube")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else if track.source == .preview {
                Text("30-second preview")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    private var seekBar: some View {
        VStack(spacing: 4) {
            Slider(value: Binding(
                get: { scrubbing ? scrubValue : player.currentTime },
                set: { scrubValue = $0 }),
                   in: 0...max(1, player.duration),
                   onEditingChanged: { editing in
                       scrubbing = editing
                       if !editing { player.seek(to: scrubValue) }
                   })
            HStack {
                Text(formatTime(scrubbing ? scrubValue : player.currentTime))
                Spacer()
                Text(formatTime(player.duration))
            }
            .font(.caption.monospacedDigit())
            .foregroundColor(.secondary)
        }
    }

    private var controls: some View {
        LiquidGlassGroup(spacing: 18) {
            HStack(spacing: store.playerStyle == .material ? 22 : 16) {
                Button {
                    player.shuffle.toggle()
                } label: {
                    Image(systemName: "shuffle")
                        .foregroundColor(player.shuffle ? store.theme.color : .secondary)
                        .frame(width: 46, height: 46)
                        .liquidGlassCircle(interactive: true,
                                           tint: player.shuffle ? store.theme.color : nil)
                }
                .buttonStyle(.plain)
                Button { player.previous() } label: {
                    Image(systemName: "backward.fill").font(.title3)
                        .frame(width: 56, height: 56)
                        .liquidGlassCircle(interactive: true)
                }
                .buttonStyle(.plain)
                Button { player.togglePlayPause() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: store.playerStyle == .material ? 36 : 32,
                                      weight: .bold))
                        .foregroundColor(store.theme.color)
                        .frame(width: store.playerStyle == .material ? 88 : 78,
                               height: store.playerStyle == .material ? 88 : 78)
                        .liquidGlassCircle(interactive: true, tint: store.theme.color)
                }
                .buttonStyle(.plain)
                Button { player.next() } label: {
                    Image(systemName: "forward.fill").font(.title3)
                        .frame(width: 56, height: 56)
                        .liquidGlassCircle(interactive: true)
                }
                .buttonStyle(.plain)
                Button { player.cycleRepeat() } label: {
                    Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                        .foregroundColor(player.repeatMode == .off ? .secondary : store.theme.color)
                        .frame(width: 46, height: 46)
                        .liquidGlassCircle(interactive: true,
                                           tint: player.repeatMode == .off ? nil : store.theme.color)
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundColor(.primary)
    }

    private func secondaryControls(_ track: Track) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 22) {
                Button {
                    store.toggleFavourite(track)
                } label: {
                    Image(systemName: store.isFavourite(track) ? "heart.fill" : "heart")
                        .foregroundColor(store.isFavourite(track)
                                         ? store.theme.color : .secondary)
                }
                Button {
                    showingLyrics.toggle()
                } label: {
                    Image(systemName: "quote.bubble")
                        .foregroundColor(showingLyrics ? store.theme.color : .secondary)
                }
                Button {
                    showingQueue = true
                } label: {
                    Image(systemName: "list.bullet")
                        .foregroundColor(.secondary)
                }
                Button {
                    showingEQ = true
                } label: {
                    Image(systemName: "slider.vertical.3")
                        .foregroundColor(.secondary)
                }
                downloadButton(track)
                AirPlayButton()
                    .frame(width: 28, height: 28)
            }
            .font(.title3)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .liquidGlassCapsule(interactive: true)

            HStack(spacing: 16) {
                Menu {
                    ForEach([0.75, 1.0, 1.25, 1.5, 1.75, 2.0], id: \.self) { speed in
                        Button("\(speed, specifier: "%.2f")×") {
                            player.setRate(Float(speed))
                        }
                    }
                } label: {
                    Label("\(Double(player.rate), specifier: "%.2f")×",
                          systemImage: "gauge.with.dots.needle.33percent")
                        .font(.subheadline)
                }
                Menu {
                    Button("Off") { player.setSleepTimer(minutes: nil) }
                    ForEach([5, 10, 15, 30, 45, 60], id: \.self) { minutes in
                        Button("\(minutes) minutes") {
                            player.setSleepTimer(minutes: minutes)
                        }
                    }
                } label: {
                    Label(sleepLabel, systemImage: "moon.zzz")
                        .font(.subheadline)
                }
            }
            .foregroundColor(.secondary)

            HStack(spacing: 18) {
                Toggle("Endless", isOn: $player.endlessEnabled)
                Toggle("Smart Shuffle", isOn: $player.smartShuffleEnabled)
            }
            .font(.subheadline)
            .tint(store.theme.color)
        }
    }

    @ViewBuilder
    private func downloadButton(_ track: Track) -> some View {
        if store.isDownloaded(track) || track.source == .local {
            Image(systemName: "checkmark.circle.fill")
                .foregroundColor(store.theme.color)
                .accessibilityLabel("Downloaded")
        } else if store.downloadingTrackIDs.contains(track.id) {
            ProgressView()
        } else if store.canDownload(track) {
            Button {
                store.downloadTrack(track)
            } label: {
                Image(systemName: "arrow.down.circle")
                    .foregroundColor(.secondary)
            }
            .accessibilityLabel("Download for offline playback")
        } else {
            Image(systemName: "arrow.down.circle")
                .foregroundColor(.secondary.opacity(0.35))
                .accessibilityLabel(
                    "Downloads aren't available for catalogue songs")
        }
    }

    private var sleepLabel: String {
        if let ends = player.sleepEndsAt {
            let minutes = max(1, Int(ends.timeIntervalSinceNow / 60) + 1)
            return "Sleep \(minutes)m"
        }
        return "Sleep"
    }
}

struct VinylView: View {
    var track: Track
    var isPlaying: Bool
    @State private var spinning = false

    var body: some View {
        ZStack {
            Circle().fill(Color.black).frame(width: 300, height: 300)
            ForEach([280, 240, 200], id: \.self) { diameter in
                Circle()
                    .stroke(Color.white.opacity(0.14), lineWidth: 1)
                    .frame(width: CGFloat(diameter), height: CGFloat(diameter))
            }
            ArtworkView(track: track, size: 150, cornerRadius: 75)
            Circle().fill(Color.white).frame(width: 14, height: 14)
        }
        .rotationEffect(.degrees(spinning ? 360 : 0))
        .animation(isPlaying
                   ? .linear(duration: 6).repeatForever(autoreverses: false)
                   : .default,
                   value: spinning)
        .onAppear { spinning = isPlaying }
        .onChange(of: isPlaying) { _, playing in
            spinning = playing
        }
    }
}

struct QueueView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(player.queue.enumerated()),
                        id: \.element.id) { index, track in
                    Button {
                        player.play(tracks: player.queue, startIndex: index)
                    } label: {
                        TrackRow(track: track,
                                 isCurrent: index == player.currentIndex,
                                 isPlaying: player.isPlaying)
                    }
                }
            }
            .navigationTitle("Queue")
            .toolbar {
                Button("Done") { dismiss() }
            }
        }
    }
}

struct LyricsView: View {
    var track: Track
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var player: AudioPlayer
    @State private var result: LyricsResult?
    @State private var loading = true

    var body: some View {
        Group {
            if loading {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Finding lyrics…").font(.subheadline)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
            } else if let result = result, !result.lines.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(result.lines) { line in
                                Text(line.text)
                                    .font(line.id == currentLineID
                                          ? .title3.bold() : .body)
                                    .foregroundColor(line.id == currentLineID
                                                     ? store.theme.color
                                                     : .primary.opacity(0.75))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .id(line.id)
                                    .onTapGesture {
                                        if let time = line.time {
                                            player.seek(to: time)
                                        }
                                    }
                            }
                        }
                        .padding(.vertical, 8)
                    }
                    .onChange(of: currentLineID) { _, newID in
                        if let newID = newID {
                            withAnimation { proxy.scrollTo(newID, anchor: .center) }
                        }
                    }
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "quote.bubble")
                        .font(.largeTitle).foregroundColor(.secondary)
                    Text("No lyrics found for this track.")
                        .font(.subheadline).foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .task(id: track.id) {
            loading = true
            result = await LyricsService.lyrics(title: track.title,
                                                artist: track.artist)
            loading = false
        }
    }

    private var currentLineID: Int? {
        guard let result = result, result.isSynced else { return nil }
        var current: Int? = nil
        for line in result.lines {
            if let time = line.time, time <= player.currentTime {
                current = line.id
            }
        }
        return current
    }
}

struct EQView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.dismiss) private var dismiss
    @State private var newPresetName = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Preset — \(player.eqPresetName)") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(AudioPlayer.eqPresets.enumerated()), id: \.offset) { _, preset in
                                Button(preset.name) {
                                    player.applyEQPreset(name: preset.name,
                                                         gains: preset.gains)
                                }
                                .buttonStyle(.plain)
                                .font(.subheadline.weight(.medium))
                                .foregroundColor(player.eqPresetName == preset.name
                                                 ? store.theme.color : .primary)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(NocturneDesign.surface,
                                            in: Capsule())
                                .overlay(Capsule().stroke(
                                    player.eqPresetName == preset.name
                                        ? store.theme.color
                                        : NocturneDesign.hairline,
                                    lineWidth: 1))
                            }
                        }
                    }
                }
                if !player.savedEQPresets.isEmpty {
                    Section("Your presets") {
                        ForEach(Array(player.savedEQPresets.enumerated()), id: \.offset) { _, preset in
                            HStack {
                                Button(preset.name) {
                                    player.applyEQPreset(name: preset.name,
                                                         gains: preset.gains)
                                }
                                Spacer()
                                Button(role: .destructive) {
                                    player.deleteSavedEQPreset(name: preset.name)
                                } label: {
                                    Image(systemName: "trash")
                                }
                            }
                        }
                    }
                }
                Section("Equalizer") {
                    ForEach(0..<10, id: \.self) { band in
                        HStack {
                            Text(bandLabel(band))
                                .font(.caption.monospacedDigit())
                                .frame(width: 52, alignment: .leading)
                            Slider(value: Binding(
                                get: { Double(player.eqGains[band]) },
                                set: { player.setEQGain(band: band, gain: Float($0)) }),
                                   in: -12...12, step: 0.5)
                            Text("\(player.eqGains[band], specifier: "%.0f") dB")
                                .font(.caption.monospacedDigit())
                                .frame(width: 48, alignment: .trailing)
                        }
                    }
                }
                Section("Save these settings") {
                    HStack {
                        TextField("Name", text: $newPresetName)
                        Button("Save") {
                            player.saveCurrentEQPreset(name: newPresetName)
                            newPresetName = ""
                        }
                        .disabled(newPresetName.isEmpty)
                    }
                }
                Section {
                    Text("The equalizer applies to local files you imported. Streamed previews and podcasts play through Apple's standard player, which has no EQ hook — so EQ does not change those.")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            .navigationTitle("Equalizer")
            .toolbar {
                Button("Done") { dismiss() }
            }
        }
        .tint(store.theme.color)
    }

    private func bandLabel(_ band: Int) -> String {
        let frequency = AudioPlayer.eqFrequencies[band]
        if frequency >= 1000 {
            return "\(Int(frequency / 1000)) kHz"
        }
        return "\(Int(frequency)) Hz"
    }
}
