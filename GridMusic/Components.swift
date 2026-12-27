import SwiftUI
import AVKit
import UniformTypeIdentifiers
import UIKit
import AVFoundation

struct ArtworkView: View {
    var track: Track?
    var artworkURL: String?
    var size: CGFloat
    var cornerRadius: CGFloat = NocturneDesign.radiusSmall
    @EnvironmentObject private var store: LibraryStore

    var body: some View {
        artworkContent
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }

    @ViewBuilder
    private var artworkContent: some View {
        if let track = track, let image = LibraryStore.localArtworkImage(for: track) {
            Image(uiImage: image).resizable().scaledToFill()
        } else if let url = remoteURL {
            remoteArtwork(url)
        } else {
            placeholder
        }
    }

    private var remoteURL: URL? {
        guard let urlString: String = artworkURL ?? track?.artworkURL else { return nil }
        return URL(string: urlString)
    }

    private func remoteArtwork(_ url: URL) -> some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                placeholder
            }
        }
    }

    /// No artwork: a flat ink/paper tile with the track's initial
    /// (or a quiet music note), never a gradient.
    private var placeholder: some View {
        ZStack {
            NocturneDesign.surface
            if let initial = track?.title.first {
                Text(String(initial).uppercased())
                    .font(.system(size: size * 0.42, weight: .semibold,
                                  design: .serif))
                    .foregroundColor(.secondary)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.32))
                    .foregroundColor(.secondary)
            }
        }
    }
}

struct TrackRow: View {
    var track: Track
    var isCurrent: Bool = false
    var isPlaying: Bool = false
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.openURL) private var openURL

    var body: some View {
        rowContent
            .contentShape(Rectangle())
            .contextMenu { trackMenu }
    }

    private var rowContent: some View {
        HStack(spacing: 12) {
            ArtworkView(track: track, size: 48)
            titleBlock
            Spacer()
            statusIcons
        }
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(track.title)
                .font(.body)
                .lineLimit(1)
                .foregroundColor(titleColor)
            Text(subtitle)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
    }

    private var titleColor: Color {
        isCurrent ? store.theme.color : Color.primary
    }

    @ViewBuilder
    private var statusIcons: some View {
        if isCurrent {
            Image(systemName: isPlaying ? "waveform" : "pause.fill")
                .foregroundColor(store.theme.color)
        }
        if store.isFavourite(track) {
            Image(systemName: "heart.fill")
                .font(.caption)
                .foregroundColor(store.theme.color)
        }
    }

    @ViewBuilder
    private var trackMenu: some View {
        downloadMenuItem
        favouriteButton
        if !store.playlists.isEmpty {
            playlistMenu
        }
        if let url = track.metadataOpenURL {
            openLinkButton(url)
        }
    }

    @ViewBuilder
    private var downloadMenuItem: some View {
        if store.isDownloaded(track) || track.source == .local {
            Label("Downloaded", systemImage: "checkmark.circle.fill")
        } else if store.downloadingTrackIDs.contains(track.id) {
            Label("Downloading…", systemImage: "arrow.down.circle")
        } else if store.canDownload(track) {
            Button {
                store.downloadTrack(track)
            } label: {
                Label("Download",
                      systemImage: "arrow.down.circle")
            }
        } else {
            // Catalogue / YouTube / Spotify songs can't be
            // downloaded — only podcast episodes and direct
            // audio links you own can.
            Label("Download unavailable for catalogue songs",
                  systemImage: "arrow.down.circle")
        }
    }

    private var favouriteButton: some View {
        Button {
            store.toggleFavourite(track)
        } label: {
            Label(favouriteLabel, systemImage: "heart")
        }
    }

    private var favouriteLabel: String {
        store.isFavourite(track) ? "Remove from Favourites" : "Add to Favourites"
    }

    private var playlistMenu: some View {
        Menu {
            ForEach(store.playlists) { playlist in
                Button(playlist.name) { store.add(track, to: playlist) }
            }
        } label: {
            Label("Add to Playlist", systemImage: "music.note.list")
        }
    }

    private func openLinkButton(_ url: URL) -> some View {
        Button {
            openURL(url)
        } label: {
            Label(openLinkLabel, systemImage: "arrow.up.forward.app")
        }
    }

    private var openLinkLabel: String {
        track.externalURL != nil ? "Open YouTube Link" : "Search on YouTube Music"
    }

    private var subtitle: String {
        var parts: [String] = []
        if !track.artist.isEmpty { parts.append(track.artist) }
        parts.append(track.sourceLabel)
        return parts.joined(separator: " · ")
    }
}

/// Tapping a playable track plays it in context. Metadata tracks with
/// an exact YouTube video play the FULL official video in-app through
/// YouTube's embed player (Settings toggle, default on); with the
/// toggle off — or no YouTube ID — tapping opens the exact imported
/// link, otherwise a YouTube Music search.
func handleTrackTap(_ track: Track, in list: [Track], index: Int,
                    player: AudioPlayer, openURL: OpenURLAction) {
    if player.isQueueable(track) {
        player.play(tracks: list, startIndex: index)
    } else if let url = track.metadataOpenURL {
        openURL(url)
    }
}

struct DocumentPicker: UIViewControllerRepresentable {
    var onPick: ([URL]) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.audio],
                                                    asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, dismiss: { dismiss() })
    }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        var onPick: ([URL]) -> Void
        var dismiss: () -> Void
        init(onPick: @escaping ([URL]) -> Void, dismiss: @escaping () -> Void) {
            self.onPick = onPick
            self.dismiss = dismiss
        }
        func documentPicker(_ controller: UIDocumentPickerViewController,
                            didPickDocumentsAt urls: [URL]) {
            onPick(urls)
            dismiss()
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            dismiss()
        }
    }
}

struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = UIColor.label
        view.activeTintColor = UIColor.systemOrange
        return view
    }
    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}

struct GenericDocumentPicker: UIViewControllerRepresentable {
    var contentTypes: [UTType]
    var allowsMultipleSelection: Bool = false
    var onPick: ([URL]) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes,
                                                    asCopy: true)
        picker.allowsMultipleSelection = allowsMultipleSelection
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> DocumentPicker.Coordinator {
        DocumentPicker.Coordinator(onPick: onPick, dismiss: { dismiss() })
    }
}

/// Optional holiday snow overlay (Appearance setting). Pure decoration.
struct SnowView: View {
    @State private var falling = false

    private struct Flake: Identifiable {
        let id: Int
        let xFraction: CGFloat
        let size: CGFloat
        let delay: Double
        let duration: Double
    }

    private var flakes: [Flake] {
        var result: [Flake] = []
        for i in 0..<40 {
            let flake = Flake(
                id: i,
                xFraction: CGFloat((i * 37) % 100) / 100.0,
                size: CGFloat(3 + (i % 4)),
                delay: Double(i % 10) * 0.7,
                duration: 7.0 + Double(i % 5)
            )
            result.append(flake)
        }
        return result
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(flakes) { flake in
                    flakeView(flake, in: geo.size)
                }
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
        .onAppear { falling = true }
    }

    private func flakeView(_ flake: Flake, in size: CGSize) -> some View {
        let animation: Animation = Animation.linear(duration: flake.duration)
            .delay(flake.delay)
            .repeatForever(autoreverses: false)
        let yPosition: CGFloat = falling ? size.height + 10 : -10
        let xPosition: CGFloat = flake.xFraction * size.width
        return Circle()
            .fill(Color.white.opacity(0.85))
            .frame(width: flake.size, height: flake.size)
            .position(x: xPosition, y: yPosition)
            .animation(animation, value: falling)
    }
}
