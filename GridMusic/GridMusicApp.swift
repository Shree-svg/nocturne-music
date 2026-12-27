import SwiftUI

@main
struct GridMusicApp: App {
    @StateObject private var store = LibraryStore()
    @StateObject private var player = AudioPlayer()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(player)
        }
    }
}
