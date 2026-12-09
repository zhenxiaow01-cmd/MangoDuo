import SwiftUI

@main
struct MangoDuoApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var preferences: PlayerUserPreferences
    @StateObject private var postureStore = DuoPostureStore()
    @StateObject private var playbackSession: PlaybackSessionStore
    @StateObject private var dataService = MGTVDataService.shared
    @StateObject private var webBridge = MGTVWebBridge.shared

    init() {
        let prefs = PlayerUserPreferences()
        _preferences = StateObject(wrappedValue: prefs)
        _playbackSession = StateObject(wrappedValue: PlaybackSessionStore(preferences: prefs))
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                // Keep the 1x1 hidden WKWebView bridge alive inside the active scene hierarchy.
                HiddenMGTVBridgeHostView()
                    .frame(width: 1, height: 1)
                    .opacity(0.01)
                    .allowsHitTesting(false)

                RootTabContainer(
                    postureStore: postureStore,
                    playbackSession: playbackSession,
                    preferences: preferences,
                    dataService: dataService,
                    webBridge: webBridge
                )
            }
            .observeDuoHinge(store: postureStore)
            .preferredColorScheme(preferences.appearance.colorScheme)
            .tint(Color("AccentColor"))
            .onChange(of: scenePhase) { _, newPhase in
                playbackSession.handleScenePhaseChange(newPhase)
            }
        }
    }
}
