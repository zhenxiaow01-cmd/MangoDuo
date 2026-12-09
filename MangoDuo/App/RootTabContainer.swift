import SwiftUI

public enum RootDestination: Hashable {
    case home
    case search
    case library
    case settings
}

/// Root navigation shell that adapts smoothly across iPhone Duo outer screen,
/// unfolded inner screen, and half-folded postures, while overlaying the persistent
/// player scene so folding/unfolding never interrupts playback.
public struct RootTabContainer: View {
    @ObservedObject var postureStore: DuoPostureStore
    @ObservedObject var playbackSession: PlaybackSessionStore
    @ObservedObject var preferences: PlayerUserPreferences
    @ObservedObject var dataService: MGTVDataService
    @ObservedObject var webBridge: MGTVWebBridge

    @State private var selectedTab: RootDestination = .home

    public var body: some View {
        DuoGeometryReader(postureStore: postureStore) { layout in
            ZStack {
                TabView(selection: $selectedTab) {
                    HomeView(
                        layout: layout,
                        dataService: dataService,
                        playbackSession: playbackSession
                    )
                    .tabItem {
                        Label("首页", systemImage: "play.tv.fill")
                    }
                    .tag(RootDestination.home)

                    SearchView(
                        layout: layout,
                        dataService: dataService,
                        playbackSession: playbackSession
                    )
                    .tabItem {
                        Label("搜索", systemImage: "magnifyingglass")
                    }
                    .tag(RootDestination.search)

                    LibraryView(
                        layout: layout,
                        dataService: dataService,
                        playbackSession: playbackSession
                    )
                    .tabItem {
                        Label("追剧", systemImage: "bookmark.fill")
                    }
                    .tag(RootDestination.library)

                    SettingsView(
                        postureStore: postureStore,
                        preferences: preferences,
                        webBridge: webBridge,
                        dataService: dataService
                    )
                    .tabItem {
                        Label("设置", systemImage: "slider.horizontal.3")
                    }
                    .tag(RootDestination.settings)
                }

                // Floating Liquid Glass Mini-Player bar when minimized (great for outer one-handed browsing)
                if playbackSession.isMinimizedMiniPlayer, let show = playbackSession.activeShow {
                    VStack {
                        Spacer()
                        MiniPlayerFloatingBar(
                            show: show,
                            session: playbackSession,
                            layout: layout
                        )
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(8)
                }

                // Persistent player overlay keeps AVPlayer / WebKit alive across fold transitions.
                if playbackSession.isPresentingPlayer {
                    DuoPlayerSceneView(
                        layout: layout,
                        postureStore: postureStore,
                        session: playbackSession,
                        preferences: preferences,
                        dataService: dataService
                    )
                    .transition(.opacity)
                    .zIndex(10)
                }
            }
            .animation(.easeInOut(duration: 0.22), value: playbackSession.isPresentingPlayer)
            .animation(.spring(duration: 0.28), value: playbackSession.isMinimizedMiniPlayer)
        }
    }
}

/// Favorites and watch history screen with instant resume.
private struct LibraryView: View {
    let layout: DuoResolvedLayout
    @ObservedObject var dataService: MGTVDataService
    @ObservedObject var playbackSession: PlaybackSessionStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if !dataService.watchHistory.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("继续观看")
                                .font(.title3.weight(.bold))
                                .padding(.horizontal)

                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 14) {
                                    ForEach(dataService.watchHistory) { record in
                                        Button {
                                            playbackSession.openShow(record.asShow(), resumeSeconds: record.positionSeconds)
                                        } label: {
                                            ContinueWatchingCard(record: record)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Text("我的追剧收藏")
                            .font(.title3.weight(.bold))
                            .padding(.horizontal)

                        if dataService.favorites.isEmpty {
                            ContentUnavailableView(
                                "还没有收藏剧集",
                                systemImage: "bookmark",
                                description: Text("在播放页点击收藏，即可在这里快速追更")
                            )
                            .padding(.vertical, 40)
                        } else {
                            let columns = Array(
                                repeating: GridItem(.flexible(), spacing: 14),
                                count: layout.recommendedGridColumns
                            )
                            LazyVGrid(columns: columns, spacing: 16) {
                                ForEach(dataService.favorites) { show in
                                    Button {
                                        playbackSession.openShow(show)
                                    } label: {
                                        PosterCardView(show: show)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal)
                        }
                    }
                }
                .padding(.vertical, 16)
            }
            .navigationTitle("追剧与历史")
        }
    }
}

private struct ContinueWatchingCard: View {
    let record: MGTVWatchRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomLeading) {
                Color.clear
                    .frame(width: 220, height: 124)
                    .overlay {
                        CachedMGTVImage(urlString: record.coverURL) {
                            LinearGradient(
                                colors: [Color.orange.opacity(0.45), Color.black.opacity(0.85)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        }
                    }
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(.white.opacity(0.25))
                        Rectangle()
                            .fill(Color.orange)
                            .frame(width: geo.size.width * record.progressFraction)
                    }
                }
                .frame(height: 3)
            }

            Text(record.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            Text("\(record.episodeTitle) · \(PlayerGestureOverlay.formatTime(record.positionSeconds))")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(width: 220)
    }
}

/// Sleek Liquid Glass floating mini-player bar allowing users to browse or search
/// one-handed on the outer screen (or inner screen) without interrupting active playback.
private struct MiniPlayerFloatingBar: View {
    let show: MGTVShow
    @ObservedObject var session: PlaybackSessionStore
    let layout: DuoResolvedLayout

    var body: some View {
        HStack(spacing: 10) {
            Color.clear
                .frame(width: 44, height: 32)
                .overlay {
                    CachedMGTVImage(urlString: show.coverURL) {
                        Color.orange.opacity(0.45)
                    }
                }
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(show.title)
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
                Text(session.currentEpisode?.displayTitle ?? "正在播放")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Button {
                session.togglePlayPause()
            } label: {
                Image(systemName: session.isPlaying ? "pause.fill" : "play.fill")
                    .font(.callout.weight(.bold))
                    .foregroundStyle(.orange)
                    .frame(width: 34, height: 34)
                    .background(.white.opacity(0.1), in: Circle())
            }
            .buttonStyle(.plain)

            Button {
                session.dismissPlayer(keepAudioInBackground: false)
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.white.opacity(0.18), lineWidth: 0.8)
        )
        .shadow(color: .black.opacity(0.35), radius: 12, x: 0, y: 4)
        .padding(.leading, 14)
        .padding(.trailing, layout.posture == .innerLandscapeSplit ? 78 : 14)
        .padding(.bottom, layout.posture == .innerLandscapeSplit ? 16 : 60)
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onTapGesture {
            session.expandFromMiniPlayer()
        }
    }
}
