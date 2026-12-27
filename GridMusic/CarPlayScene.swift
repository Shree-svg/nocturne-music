import Foundation
import UIKit
#if canImport(CarPlay)
import CarPlay

/// CarPlay audio interface — PREPARED, not enabled.
///
/// Apple only lets an app appear in CarPlay with the
/// `com.apple.developer.carplay-audio` entitlement, which Apple
/// grants on request (paid developer account required). Adding that
/// entitlement before it is granted makes signing fail, so it is
/// deliberately NOT in the shipping entitlements and the CarPlay
/// scene is NOT registered in Info.plist. This delegate compiles as
/// part of the app and does nothing until enabled.
///
/// To enable after Apple grants the entitlement (README has the full
/// steps): swap the app's CODE_SIGN_ENTITLEMENTS to
/// GridMusic/CarPlay.entitlements (it already contains the app group
/// plus the CarPlay key) and add the scene manifest entry from the
/// README to Info.plist. No code changes needed.
///
/// The lists read the same App Group snapshots as the widgets;
/// selecting a playlist posts a command the app handles in
/// ContentView, and playback itself is the normal AudioPlayer, so
/// lock-screen / steering-wheel controls work through
/// MPRemoteCommandCenter as usual.
final class CarPlaySceneDelegate: UIResponder,
                                  CPTemplateApplicationSceneDelegate {
    private var interfaceController: CPInterfaceController?

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController) {
        self.interfaceController = interfaceController
        interfaceController.setRootTemplate(makeRootTemplate(),
                                            animated: false,
                                            completion: nil)
    }

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        self.interfaceController = nil
    }

    private func makeRootTemplate() -> CPListTemplate {
        var sections: [CPListSection] = []

        let playlistItems = NocturneShared.readPlaylists().map { playlist in
            let item = CPListItem(text: playlist.name,
                                  detailText: "\(playlist.trackCount) tracks")
            item.handler = { [weak self] _, completion in
                NocturneShared.postCommand("playPlaylist:\(playlist.id)")
                self?.interfaceController?.pushTemplate(
                    CPNowPlayingTemplate.shared, animated: true,
                    completion: nil)
                completion()
            }
            return item
        }
        if !playlistItems.isEmpty {
            sections.append(CPListSection(items: playlistItems,
                                          header: "Playlists",
                                          sectionIndexTitle: nil))
        }

        let recentItems = NocturneShared.readRecent().map { track in
            let item = CPListItem(text: track.title,
                                  detailText: track.artist)
            item.handler = { [weak self] _, completion in
                NocturneShared.postCommand("playRecent:\(track.id)")
                self?.interfaceController?.pushTemplate(
                    CPNowPlayingTemplate.shared, animated: true,
                    completion: nil)
                completion()
            }
            return item
        }
        if !recentItems.isEmpty {
            sections.append(CPListSection(items: recentItems,
                                          header: "Recently Played",
                                          sectionIndexTitle: nil))
        }

        if sections.isEmpty {
            let item = CPListItem(
                text: "Open Nocturne on your iPhone",
                detailText: "Play something once so playlists appear here")
            sections = [CPListSection(items: [item], header: nil,
                                      sectionIndexTitle: nil)]
        }

        let template = CPListTemplate(title: "Nocturne Music",
                                      sections: sections)
        template.tabTitle = "Library"
        template.tabImage = UIImage(systemName: "music.note.list")
        return template
    }
}
#endif
