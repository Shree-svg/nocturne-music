import Foundation
import Combine
import AVFoundation
import MediaPlayer
import UIKit

/// Playback engine.
///
/// Two paths, deliberately:
///  - Local files play through AVAudioEngine + AVAudioUnitEQ, so the
///    10-band equalizer genuinely applies to them.
///  - Streamed previews and podcast episodes play through AVPlayer.
///    iOS gives no safe public EQ hook for AVPlayer without low-level
///    audio taps, so EQ does not apply to streams (documented in README).
final class AudioPlayer: ObservableObject {
    @Published var queue: [Track] = []
    @Published var currentIndex: Int = 0
    @Published var isPlaying: Bool = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var shuffle: Bool = false
    @Published var repeatMode: RepeatMode = .off
    @Published var rate: Float = 1.0
    @Published var sleepEndsAt: Date?
    @Published var eqGains: [Float] = Array(repeating: 0, count: 10)
    @Published var eqPresetName: String = "Flat"

    var onPlayTrack: ((Track) -> Void)?
    /// Called when the queue ends and Endless Music is on. The app fetches
    /// related tracks and appends them via appendAndPlayNext(_:).
    var onNeedMoreTracks: ((Track) -> Void)?
    @Published var endlessEnabled: Bool = false {
        didSet { UserDefaults.standard.set(endlessEnabled, forKey: "endlessEnabled") }
    }
    @Published var smartShuffleEnabled: Bool = false {
        didSet { UserDefaults.standard.set(smartShuffleEnabled, forKey: "smartShuffleEnabled") }
    }
    @Published var savedEQPresets: [(name: String, gains: [Float])] = []

    // Full songs in-app via YouTube's official embed player.
    let embedController = YouTubeEmbedController()
    @Published var usingEmbed: Bool = false
    @Published var embedError: String?
    @Published var youtubeEmbedEnabled: Bool = true {
        didSet { UserDefaults.standard.set(youtubeEmbedEnabled,
                                           forKey: "youtubeEmbedEnabled") }
    }
    /// Prefer ad-free playback (local file / podcast / official
    /// preview + artwork view) over the YouTube embed wherever a
    /// track offers both. Embed ads are YouTube's and cannot be
    /// removed; this simply avoids the embed when possible.
    @Published var preferArtworkPlayback: Bool = false {
        didSet { UserDefaults.standard.set(preferArtworkPlayback,
                                           forKey: "preferArtworkPlayback") }
    }

    /// A track can join the queue if it plays through the audio
    /// engine, or (embed setting on) it has an exact YouTube video
    /// that the official embed player can play in full.
    func isQueueable(_ track: Track) -> Bool {
        track.isPlayableInApp
            || (youtubeEmbedEnabled && track.youtubeVideoID != nil)
    }
    private var pendingResumeTime: Double = 0
    private var tickCount = 0

    var currentTrack: Track? {
        guard currentIndex >= 0 && currentIndex < queue.count else { return nil }
        return queue[currentIndex]
    }

    static let eqFrequencies: [Float] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static let eqPresets: [(name: String, gains: [Float])] = [
        ("Flat", [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        ("Bass", [6, 5, 4, 2, 0, -1, -2, -2, -1, 0]),
        ("Rock", [5, 4, 2, 0, -1, 0, 2, 3, 4, 5]),
        ("Pop", [-1, 0, 2, 4, 4, 2, 0, -1, -1, -2]),
        ("Jazz", [3, 2, 1, 2, -1, -1, 0, 2, 3, 4]),
        ("Vocal", [-3, -2, -1, 1, 4, 5, 4, 2, 0, -2])
    ]

    private var avPlayer: AVPlayer?
    private var endObserver: NSObjectProtocol?

    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let timePitch = AVAudioUnitTimePitch()
    private let eq = AVAudioUnitEQ(numberOfBands: 10)
    private var localFile: AVAudioFile?
    private var localStartOffset: Double = 0
    private var usingLocalEngine = false
    private var generation = 0
    private var timer: Timer?

    init() {
        engine.attach(node)
        engine.attach(timePitch)
        engine.attach(eq)
        engine.connect(node, to: timePitch, format: nil)
        engine.connect(timePitch, to: eq, format: nil)
        engine.connect(eq, to: engine.mainMixerNode, format: nil)
        for (index, band) in eq.bands.enumerated() {
            band.filterType = .parametric
            band.frequency = Self.eqFrequencies[index]
            band.bandwidth = 1.0
            band.gain = 0
            band.bypass = false
        }
        if let saved = UserDefaults.standard.array(forKey: "eqGains") as? [Double],
           saved.count == 10 {
            eqGains = saved.map { Float($0) }
            eqPresetName = UserDefaults.standard.string(forKey: "eqPreset") ?? "Custom"
        }
        youtubeEmbedEnabled = UserDefaults.standard
            .object(forKey: "youtubeEmbedEnabled") as? Bool ?? true
        preferArtworkPlayback = UserDefaults.standard
            .bool(forKey: "preferArtworkPlayback")
        embedController.onEnded = { [weak self] in
            self?.next(manual: false)
        }
        embedController.onStateChange = { [weak self] state in
            guard let self = self, self.usingEmbed else { return }
            if state == 1 { self.isPlaying = true }
            if state == 2 { self.isPlaying = false }
            self.embedError = self.embedController.embedError
            self.updateNowPlaying()
        }
        embedController.onProgress = { [weak self] current, total in
            guard let self = self, self.usingEmbed else { return }
            if current.isFinite && current >= 0 { self.currentTime = current }
            if total.isFinite && total > 0 { self.duration = total }
        }
        endlessEnabled = UserDefaults.standard.bool(forKey: "endlessEnabled")
        smartShuffleEnabled = UserDefaults.standard.bool(forKey: "smartShuffleEnabled")
        loadSavedEQPresets()
        setupAudioSessionObservers()
        restoreQueue()
        applyEQ()
        setupRemoteCommands()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    // MARK: Queue control

    func play(tracks: [Track], startIndex: Int) {
        let playable = tracks.filter { isQueueable($0) }
        guard !playable.isEmpty else { return }
        queue = playable
        // Map the requested index (in the original list) to the playable list.
        var mapped = 0
        if startIndex >= 0 && startIndex < tracks.count {
            let wantedID = tracks[startIndex].id
            if let found = playable.firstIndex(where: { $0.id == wantedID }) {
                mapped = found
            }
        }
        currentIndex = mapped
        startCurrent()
    }

    func playSingle(_ track: Track) {
        play(tracks: [track], startIndex: 0)
    }

    func togglePlayPause() {
        guard currentTrack != nil else { return }
        if isPlaying { pause() } else { resume() }
    }

    func pause() {
        if usingEmbed {
            embedController.pause()
        } else if usingLocalEngine {
            node.pause()
        } else {
            avPlayer?.pause()
        }
        isPlaying = false
        saveQueueState()
        updateNowPlaying()
    }

    func resume() {
        activateSession()
        if usingEmbed {
            embedController.play()
            isPlaying = true
            updateNowPlaying()
            return
        }
        if usingLocalEngine {
            if !engine.isRunning { try? engine.start() }
            node.play()
        } else if let player = avPlayer {
            player.play()
            player.rate = rate
        } else if currentTrack != nil {
            startCurrent()
            if pendingResumeTime > 1 {
                seek(to: pendingResumeTime)
                pendingResumeTime = 0
            }
            return
        }
        isPlaying = true
        updateNowPlaying()
    }

    func next(manual: Bool = true) {
        guard !queue.isEmpty else { return }
        if !manual && repeatMode == .one {
            seek(to: 0)
            resume()
            return
        }
        if shuffle && queue.count > 1 {
            var candidate = currentIndex
            while candidate == currentIndex {
                candidate = Int.random(in: 0..<queue.count)
            }
            currentIndex = candidate
        } else if currentIndex + 1 < queue.count {
            currentIndex += 1
        } else if manual || repeatMode == .all {
            currentIndex = 0
        } else if endlessEnabled, let track = currentTrack {
            // Stay on the finished track until related tracks arrive.
            isPlaying = false
            onNeedMoreTracks?(track)
            return
        } else {
            pause()
            currentTime = duration
            return
        }
        startCurrent()
    }

    func previous() {
        guard !queue.isEmpty else { return }
        if currentTime > 3 {
            seek(to: 0)
            return
        }
        currentIndex = currentIndex > 0 ? currentIndex - 1 : queue.count - 1
        startCurrent()
    }

    func seek(to seconds: Double) {
        let target = max(0, min(seconds, duration > 0 ? duration : seconds))
        currentTime = target
        if usingEmbed {
            embedController.seek(to: target)
        } else if usingLocalEngine, let file = localFile {
            let wasPlaying = isPlaying
            generation += 1
            let gen = generation
            node.stop()
            scheduleLocal(file: file, from: target, generation: gen)
            if wasPlaying { node.play() }
        } else {
            avPlayer?.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        }
        updateNowPlaying()
    }

    func skip(by seconds: Double) {
        seek(to: currentTime + seconds)
    }

    func setRate(_ newRate: Float) {
        rate = newRate
        timePitch.rate = newRate
        if usingEmbed {
            embedController.setRate(newRate)
        } else if isPlaying && !usingLocalEngine {
            avPlayer?.rate = newRate
        }
        updateNowPlaying()
    }

    func cycleRepeat() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
    }

    func setSleepTimer(minutes: Int?) {
        if let minutes = minutes {
            sleepEndsAt = Date().addingTimeInterval(Double(minutes) * 60)
        } else {
            sleepEndsAt = nil
        }
    }

    // MARK: Equalizer (applies to local-file playback)

    func applyEQPreset(name: String, gains: [Float]) {
        eqPresetName = name
        eqGains = gains
        applyEQ()
        saveEQ()
    }

    func setEQGain(band: Int, gain: Float) {
        guard band >= 0 && band < eqGains.count else { return }
        eqGains[band] = gain
        eqPresetName = "Custom"
        applyEQ()
        saveEQ()
    }

    private func applyEQ() {
        for (index, band) in eq.bands.enumerated() where index < eqGains.count {
            band.gain = eqGains[index]
        }
    }

    private func saveEQ() {
        UserDefaults.standard.set(eqGains.map { Double($0) }, forKey: "eqGains")
        UserDefaults.standard.set(eqPresetName, forKey: "eqPreset")
    }

    // MARK: Starting a track

    private func activateSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)
        UIApplication.shared.beginReceivingRemoteControlEvents()
    }

    /// Streamed previews / podcast episodes via AVPlayer.
    private func startStream(_ track: Track, generation gen: Int) {
        guard let stream = track.streamURL,
              let url = URL(string: stream) else {
            isPlaying = false
            return
        }
        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        player.allowsExternalPlayback = true
        avPlayer = player
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in
            guard let self = self, self.generation == gen else { return }
            self.next(manual: false)
        }
        player.play()
        player.rate = rate
        isPlaying = true
    }

    /// App moved to the background. Local files, podcasts and
    /// previews keep playing (audio background mode + .playback
    /// session); the embed is handed to its background host, but
    /// YouTube may still pause it — Picture-in-Picture from the
    /// video controls is the reliable way to keep an embed going.
    func handleBackground() {
        if isPlaying && !usingEmbed {
            activateSession()
        }
        if usingEmbed {
            embedController.detachToBackground()
        }
        saveQueueState()
        updateNowPlaying()
    }

    private var wasPlayingBeforeInterruption = false

    private func setupAudioSessionObservers() {
        let center = NotificationCenter.default
        center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(), queue: .main
        ) { [weak self] note in
            guard let self = self,
                  let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey]
                    as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw)
            else { return }
            if type == .began {
                self.wasPlayingBeforeInterruption = self.isPlaying
                if self.usingLocalEngine { self.node.pause() }
                self.avPlayer?.pause()
                self.isPlaying = false
                self.updateNowPlaying()
            } else if type == .ended {
                let optionsRaw = note.userInfo?[
                    AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                let options = AVAudioSession.InterruptionOptions(
                    rawValue: optionsRaw)
                if options.contains(.shouldResume)
                    && self.wasPlayingBeforeInterruption {
                    self.resume()
                }
                self.wasPlayingBeforeInterruption = false
            }
        }
        center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(), queue: .main
        ) { [weak self] note in
            guard let self = self,
                  let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey]
                    as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: raw)
            else { return }
            if reason == .oldDeviceUnavailable && self.isPlaying {
                self.pause()
            }
        }
        // Headphones / AirPlay / sample-rate changes stop the
        // engine; restart it and re-schedule from the current
        // position instead of silently dying in the background.
        center.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine, queue: .main
        ) { [weak self] _ in
            guard let self = self, self.usingLocalEngine,
                  self.isPlaying, let file = self.localFile else { return }
            self.activateSession()
            try? self.engine.start()
            self.generation += 1
            let gen = self.generation
            self.node.stop()
            self.scheduleLocal(file: file, from: self.currentTime,
                               generation: gen)
            self.node.play()
        }
    }

    private func stopCurrentEngines() {
        generation += 1
        if let observer = endObserver {
            NotificationCenter.default.removeObserver(observer)
            endObserver = nil
        }
        avPlayer?.pause()
        avPlayer = nil
        embedController.stop()
        usingEmbed = false
        embedError = nil
        node.stop()
        if engine.isRunning { engine.stop() }
        localFile = nil
        usingLocalEngine = false
    }

    private func startCurrent() {
        guard let track = currentTrack else { return }
        stopCurrentEngines()
        activateSession()
        currentTime = 0
        duration = track.duration ?? 0
        let gen = generation

        if track.source == .local, let url = LibraryStore.localFileURL(for: track) {
            do {
                let file = try AVAudioFile(forReading: url)
                localFile = file
                usingLocalEngine = true
                duration = Double(file.length) / file.processingFormat.sampleRate
                timePitch.rate = rate
                applyEQ()
                try engine.start()
                scheduleLocal(file: file, from: 0, generation: gen)
                node.play()
                isPlaying = true
            } catch {
                isPlaying = false
            }
        } else if preferArtworkPlayback, track.streamURL != nil {
            // Ad-free route chosen in Settings: official preview /
            // podcast stream + artwork instead of the embed.
            startStream(track, generation: gen)
        } else if youtubeEmbedEnabled, let videoID = track.youtubeVideoID {
            // Full official video via YouTube's embed player. Ads may
            // play and background playback is YouTube-restricted;
            // see YouTubeEmbed.swift / README.
            usingEmbed = true
            embedController.load(videoID: videoID, autoplay: true)
            embedController.setRate(rate)
            isPlaying = true
        } else if track.streamURL != nil {
            startStream(track, generation: gen)
        } else {
            isPlaying = false
            return
        }
        onPlayTrack?(track)
        updateNowPlaying()
        loadRemoteArtwork(for: track)
    }

    private func scheduleLocal(file: AVAudioFile, from seconds: Double, generation gen: Int) {
        let sampleRate = file.processingFormat.sampleRate
        let startFrame = AVAudioFramePosition(seconds * sampleRate)
        let remaining = file.length - startFrame
        guard remaining > 0 else { return }
        localStartOffset = seconds
        node.scheduleSegment(file, startingFrame: startFrame,
                             frameCount: AVAudioFrameCount(remaining), at: nil) { [weak self] in
            DispatchQueue.main.async {
                guard let self = self, self.generation == gen, self.isPlaying else { return }
                // Completion also fires on stop(); only advance near the real end.
                if self.duration > 0 && self.currentTime >= self.duration - 2.0 {
                    self.next(manual: false)
                }
            }
        }
    }

    private func tick() {
        tickCount += 1
        if tickCount % 10 == 0 && isPlaying { saveQueueState() }
        if let ends = sleepEndsAt, Date() >= ends {
            sleepEndsAt = nil
            pause()
        }
        guard currentTrack != nil else { return }
        if usingEmbed {
            // currentTime/duration arrive via embedController.onProgress.
        } else if usingLocalEngine {
            if let nodeTime = node.lastRenderTime,
               let playerTime = node.playerTime(forNodeTime: nodeTime),
               playerTime.sampleRate > 0 {
                let elapsed = Double(playerTime.sampleTime) / playerTime.sampleRate
                if elapsed >= 0 {
                    currentTime = min(localStartOffset + elapsed,
                                      duration > 0 ? duration : localStartOffset + elapsed)
                }
            }
        } else if let player = avPlayer {
            let seconds = CMTimeGetSeconds(player.currentTime())
            if seconds.isFinite && seconds >= 0 { currentTime = seconds }
            if let itemDuration = player.currentItem?.duration {
                let total = CMTimeGetSeconds(itemDuration)
                if total.isFinite && total > 0 { duration = total }
            }
        }
    }

    // MARK: Endless / Smart Shuffle / resume / saved EQ

    func appendAndPlayNext(_ tracks: [Track]) {
        let existing = Set(queue.map { $0.id })
        let fresh = tracks.filter { isQueueable($0) && !existing.contains($0.id) }
        guard !fresh.isEmpty else {
            pause()
            return
        }
        queue.append(contentsOf: fresh)
        currentIndex += 1
        if currentIndex >= queue.count { currentIndex = queue.count - 1 }
        startCurrent()
    }

    /// Mixes related tracks into the upcoming queue (Smart Shuffle).
    func insertSmartShuffle(_ tracks: [Track]) {
        let existing = Set(queue.map { $0.id })
        let fresh = tracks.filter { isQueueable($0) && !existing.contains($0.id) }
        guard !fresh.isEmpty else { return }
        var insertAt = currentIndex + 1
        for track in fresh {
            if insertAt >= queue.count {
                queue.append(track)
            } else {
                queue.insert(track, at: insertAt)
            }
            insertAt += 2
        }
    }

    private struct SavedQueue: Codable {
        var queue: [Track]
        var index: Int
        var time: Double
    }

    func saveQueueState() {
        guard !queue.isEmpty else { return }
        let saved = SavedQueue(queue: queue, index: currentIndex, time: currentTime)
        if let data = try? JSONEncoder().encode(saved) {
            UserDefaults.standard.set(data, forKey: "savedQueue")
        }
    }

    private func restoreQueue() {
        guard let data = UserDefaults.standard.data(forKey: "savedQueue"),
              let saved = try? JSONDecoder().decode(SavedQueue.self, from: data),
              !saved.queue.isEmpty else { return }
        queue = saved.queue
        currentIndex = min(max(0, saved.index), saved.queue.count - 1)
        pendingResumeTime = saved.time
        currentTime = saved.time
        duration = currentTrack?.duration ?? 0
    }

    func saveCurrentEQPreset(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        savedEQPresets.removeAll { $0.name == trimmed }
        savedEQPresets.append((name: trimmed, gains: eqGains))
        persistSavedEQPresets()
    }

    func deleteSavedEQPreset(name: String) {
        savedEQPresets.removeAll { $0.name == name }
        persistSavedEQPresets()
    }

    private func persistSavedEQPresets() {
        let dict: [String: [Double]] = Dictionary(uniqueKeysWithValues:
            savedEQPresets.map { ($0.name, $0.gains.map { Double($0) }) })
        UserDefaults.standard.set(dict, forKey: "savedEQPresets")
    }

    private func loadSavedEQPresets() {
        guard let dict = UserDefaults.standard.dictionary(forKey: "savedEQPresets")
                as? [String: [Double]] else { return }
        savedEQPresets = dict.keys.sorted().compactMap {
            (name: String) -> (name: String, gains: [Float])? in
            guard let gains = dict[name], gains.count == 10 else { return nil }
            return (name: name, gains: gains.map { Float($0) })
        }
    }

    // MARK: Now Playing + remote commands

    private func updateNowPlaying() {
        guard let track = currentTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            LiveActivityManager.shared.end()
            return
        }
        LiveActivityManager.shared.sync(track: track, isPlaying: isPlaying,
                                        currentTime: currentTime,
                                        duration: duration)
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(rate) : 0.0
        ]
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        if let image = LibraryStore.localArtworkImage(for: track) {
            info[MPMediaItemPropertyArtwork] =
                MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func loadRemoteArtwork(for track: Track) {
        guard let urlString = track.artworkURL, let url = URL(string: urlString) else { return }
        let trackID = track.id
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data = data, let image = UIImage(data: data) else { return }
            DispatchQueue.main.async {
                guard let self = self, self.currentTrack?.id == trackID else { return }
                var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
                info[MPMediaItemPropertyArtwork] =
                    MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                MPNowPlayingInfoCenter.default().nowPlayingInfo = info
            }
        }.resume()
    }

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            self?.resume(); return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            self?.pause(); return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.togglePlayPause(); return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            self?.next(); return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            self?.previous(); return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            self?.seek(to: positionEvent.positionTime)
            return .success
        }
        center.skipForwardCommand.preferredIntervals = [15]
        center.skipForwardCommand.addTarget { [weak self] _ in
            self?.skip(by: 15); return .success
        }
        center.skipBackwardCommand.preferredIntervals = [15]
        center.skipBackwardCommand.addTarget { [weak self] _ in
            self?.skip(by: -15); return .success
        }
    }
}
