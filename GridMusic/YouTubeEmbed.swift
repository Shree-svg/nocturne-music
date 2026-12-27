import Foundation
import SwiftUI
import WebKit

/// Full songs inside Nocturne via YouTube's OFFICIAL IFrame Player API.
///
/// This is the legitimate route: the official youtube-nocookie embed
/// plays the full video in-app. Nothing is scraped, downloaded or
/// ad-stripped — YouTube controls playback, ads may play, and
/// background/lock-screen playback of embeds is restricted by YouTube
/// (it may pause when the app backgrounds). Local files and podcasts
/// keep true background playback through the normal audio engine.
final class YouTubeEmbedController: NSObject, ObservableObject,
                                    WKScriptMessageHandler, WKNavigationDelegate {
    @Published var isReady = false
    @Published var embedError: String?
    @Published var currentVideoID: String?

    /// Called on the main queue. State codes follow the IFrame API:
    /// -1 unstarted, 0 ended, 1 playing, 2 paused, 3 buffering, 5 cued.
    var onStateChange: ((Int) -> Void)?
    var onEnded: (() -> Void)?
    var onProgress: ((Double, Double) -> Void)?

    let webView: WKWebView
    private var pendingVideoID: String?
    private var pendingAutoplay = true
    private var pollTimer: Timer?
    /// The always-present 1pt host in ContentView that keeps the web
    /// view (and therefore playback) alive when the player sheet with
    /// the visible video is dismissed.
    weak var backgroundContainer: UIView?
    /// The visible video container in PlayerView, while it exists.
    /// When it goes away (Artwork view chosen, sheet closed) the
    /// web view MUST be handed back to the background host —
    /// leaving it inside a dismantled container takes it out of
    /// the window hierarchy and iOS pauses the media, which made
    /// artwork-mode play/pause appear dead.
    weak var visibleContainer: UIView?

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.allowsAirPlayForMediaPlayback = true
        // Lets the user pop the embed into Picture-in-Picture from
        // the video controls, so it can keep playing over other
        // apps. Plain background audio for embeds is still
        // restricted by YouTube itself.
        configuration.allowsPictureInPictureMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.scrollView.isScrollEnabled = false
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.configuration.userContentController.add(self, name: "nocturne")
        webView.loadHTMLString(Self.playerHTML,
                               baseURL: URL(string: "https://www.youtube-nocookie.com"))
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.5,
                                         repeats: true) { [weak self] _ in
            self?.pollProgress()
        }
    }

    deinit {
        pollTimer?.invalidate()
    }

    // MARK: Control

    func load(videoID: String, autoplay: Bool = true) {
        embedError = nil
        currentVideoID = videoID
        pendingVideoID = videoID
        pendingAutoplay = autoplay
        guard isReady else { return }
        run("loadVideo('\(videoID)', \(autoplay ? "true" : "false"))")
    }

    func play() { run("player && player.playVideo()") }
    func pause() { run("player && player.pauseVideo()") }
    func stop() {
        currentVideoID = nil
        pendingVideoID = nil
        run("player && player.stopVideo()")
    }
    func seek(to seconds: Double) {
        run("player && player.seekTo(\(max(0, seconds)), true)")
    }
    func setRate(_ rate: Float) {
        run("player && player.setPlaybackRate(\(rate))")
    }

    private func run(_ script: String) {
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    private func pollProgress() {
        guard isReady, currentVideoID != nil else { return }
        webView.evaluateJavaScript(
            "player ? [player.getCurrentTime() || 0, player.getDuration() || 0] : [0,0]"
        ) { [weak self] result, _ in
            guard let self = self,
                  let values = result as? [NSNumber], values.count == 2 else { return }
            self.onProgress?(values[0].doubleValue, values[1].doubleValue)
        }
    }

    // MARK: WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }
        switch type {
        case "ready":
            isReady = true
            if let pending = pendingVideoID {
                run("loadVideo('\(pending)', \(pendingAutoplay ? "true" : "false"))")
            }
        case "state":
            let state = (body["state"] as? NSNumber)?.intValue ?? -1
            onStateChange?(state)
            if state == 0 { onEnded?() }
        case "error":
            let code = (body["code"] as? NSNumber)?.intValue ?? 0
            // 101/150 = embedding disabled by the video owner.
            embedError = (code == 101 || code == 150)
                ? "This video can't be played inside other apps (embedding is disabled by its owner). Open it in YouTube instead."
                : "YouTube couldn't play this video here (error \(code)). Open it in YouTube instead."
            onStateChange?(2)
        default:
            break
        }
    }

    // MARK: Hosting (visible video in player, hidden host otherwise)

    func attach(to container: UIView, visible: Bool = false) {
        if visible { visibleContainer = container }
        guard webView.superview !== container else { return }
        webView.removeFromSuperview()
        webView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            webView.topAnchor.constraint(equalTo: container.topAnchor),
            webView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
    }

    func detachToBackground() {
        visibleContainer = nil
        if let background = backgroundContainer {
            attach(to: background)
        }
    }

    /// Called when the visible video host is dismantled (Artwork
    /// view selected or player sheet closed).
    func visibleHostRemoved(_ container: UIView) {
        if visibleContainer === container {
            detachToBackground()
        }
    }

    private static let playerHTML = """
    <!DOCTYPE html>
    <html><head><meta name="viewport" content="width=device-width, initial-scale=1">
    <style>html,body{margin:0;padding:0;background:#000;height:100%}
    #player{width:100%;height:100%}</style></head>
    <body><div id="player"></div>
    <script src="https://www.youtube.com/iframe_api"></script>
    <script>
    var player = null;
    function post(type, extra) {
      var msg = {type: type};
      if (extra) { for (var k in extra) msg[k] = extra[k]; }
      window.webkit.messageHandlers.nocturne.postMessage(msg);
    }
    function onYouTubeIframeAPIReady() {
      player = new YT.Player('player', {
        host: 'https://www.youtube-nocookie.com',
        playerVars: {playsinline: 1, rel: 0, modestbranding: 1},
        events: {
          onReady: function() { post('ready'); },
          onStateChange: function(e) { post('state', {state: e.data}); },
          onError: function(e) { post('error', {code: e.data}); }
        }
      });
    }
    function loadVideo(id, autoplay) {
      if (!player) return;
      if (autoplay) { player.loadVideoById(id); }
      else { player.cueVideoById(id); }
    }
    </script></body></html>
    """
}

/// SwiftUI host for the shared embed web view. The same WKWebView is
/// reparented between the hidden background host (ContentView, keeps
/// playback alive) and the visible video area (PlayerView).
struct YouTubeEmbedHostView: UIViewRepresentable {
    var controller: YouTubeEmbedController
    var isBackgroundHost: Bool = false

    final class Coordinator {
        var controller: YouTubeEmbedController?
        var isBackgroundHost = false
    }

    func makeCoordinator() -> Coordinator {
        let coordinator = Coordinator()
        coordinator.controller = controller
        coordinator.isBackgroundHost = isBackgroundHost
        return coordinator
    }

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .black
        if isBackgroundHost {
            controller.backgroundContainer = container
            if controller.visibleContainer == nil {
                controller.attach(to: container)
            }
        } else {
            controller.attach(to: container, visible: true)
        }
        return container
    }

    func updateUIView(_ container: UIView, context: Context) {
        if isBackgroundHost {
            controller.backgroundContainer = container
            // Reclaim the web view whenever no visible host owns it
            // (e.g. Artwork view is showing). Without this it stays
            // in a dismantled container and playback pauses.
            if controller.visibleContainer == nil
                && controller.webView.superview !== container {
                controller.attach(to: container)
            }
        } else if controller.webView.superview !== container {
            controller.attach(to: container, visible: true)
        }
    }

    static func dismantleUIView(_ container: UIView,
                                coordinator: Coordinator) {
        // Visible host went away (Artwork view / sheet closed):
        // hand the web view straight back to the background host
        // so playback continues and play/pause keep working.
        if !coordinator.isBackgroundHost {
            coordinator.controller?.visibleHostRemoved(container)
        }
    }
}
