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

/// Favorites and watch history screen with instant resume, dual-platform badges,
/// individual removal context menus, and one-tap history clear.
private struct LibraryView: View {
    let layout: DuoResolvedLayout
    @ObservedObject var dataService: MGTVDataService
    @ObservedObject var playbackSession: PlaybackSessionStore
    @State private var showClearHistoryConfirm: Bool = false

    private var trailingInset: CGFloat {
        layout.posture == .innerLandscapeSplit ? 74 : 16
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if !dataService.watchHistory.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("继续观看")
                                    .font(.title3.weight(.bold))
                                Spacer()
                                Button("清空记录") {
                                    showClearHistoryConfirm = true
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            }
                            .padding(.leading, 16)
                            .padding(.trailing, trailingInset)

                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 14) {
                                    ForEach(dataService.watchHistory) { record in
                                        Button {
                                            playbackSession.openShow(record.asShow(), resumeSeconds: record.positionSeconds)
                                        } label: {
                                            ContinueWatchingCard(record: record)
                                        }
                                        .buttonStyle(.plain)
                                        .contextMenu {
                                            Button(role: .destructive) {
                                                dataService.removeWatchRecord(record)
                                            } label: {
                                                Label("删除这条记录", systemImage: "trash")
                                            }
                                        }
                                    }
                                }
                                .padding(.leading, 16)
                                .padding(.trailing, trailingInset)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("我的追剧收藏")
                                .font(.title3.weight(.bold))
                            if !dataService.favorites.isEmpty {
                                Text("\(dataService.favorites.count)")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.orange)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(Color.orange.opacity(0.15), in: Capsule())
                            }
                        }
                        .padding(.leading, 16)
                        .padding(.trailing, trailingInset)

                        if dataService.favorites.isEmpty {
                            ContentUnavailableView(
                                "还没有收藏剧集",
                                systemImage: "bookmark",
                                description: Text("在首页或播放页点击收藏，芒果TV 与腾讯视频剧集都会同步在这里")
                            )
                            .padding(.vertical, 40)
                        } else {
                            let gridCount = layout.posture == .innerLandscapeSplit
                                ? max(4, layout.recommendedGridColumns - 1)
                                : layout.recommendedGridColumns
                            let columns = Array(
                                repeating: GridItem(.flexible(), spacing: 14),
                                count: gridCount
                            )
                            LazyVGrid(columns: columns, spacing: 16) {
                                ForEach(dataService.favorites) { show in
                                    Button {
                                        playbackSession.openShow(show)
                                    } label: {
                                        PosterCardView(show: show, showPlatformBadge: true)
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        Button(role: .destructive) {
                                            dataService.toggleFavorite(show)
                                        } label: {
                                            Label("取消收藏", systemImage: "bookmark.slash")
                                        }
                                    }
                                }
                            }
                            .padding(.leading, 16)
                            .padding(.trailing, trailingInset)
                        }
                    }
                }
                .padding(.vertical, 16)
                .padding(.bottom, playbackSession.isMinimizedMiniPlayer ? 84 : 16)
            }
            .navigationTitle("追剧与历史")
            .alert("清空全部观看记录？", isPresented: $showClearHistoryConfirm) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) {
                    dataService.clearWatchHistory()
                }
            }
        }
    }
}

private struct ContinueWatchingCard: View {
    let record: MGTVWatchRecord

    private var accentColor: Color {
        record.platform == .tencent
            ? Color(red: 0.08, green: 0.78, blue: 0.96)
            : Color.orange
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomLeading) {
                Color.clear
                    .frame(width: 224, height: 126)
                    .overlay {
                        CachedMGTVImage(urlString: record.coverURL) {
                            LinearGradient(
                                colors: [accentColor.opacity(0.45), Color.black.opacity(0.85)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        }
                    }
                    .clipped()
                    .overlay(alignment: .topLeading) {
                        Text(record.platform.shortBadge)
                            .font(.system(size: 9.5, weight: .heavy))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2.5)
                            .background(accentColor, in: Capsule())
                            .padding(8)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                if record.progressFraction > 0.01 {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Rectangle().fill(.white.opacity(0.25))
                            Rectangle()
                                .fill(accentColor)
                                .frame(width: geo.size.width * record.progressFraction)
                        }
                    }
                    .frame(height: 3.5)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            Text(record.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            Text(
                record.positionSeconds > 5
                    ? "\(record.episodeTitle) · \(PlayerGestureOverlay.formatTime(record.positionSeconds))"
                    : record.episodeTitle
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .frame(width: 224)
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
                    .font(.body.weight(.bold))
                    .foregroundStyle(show.platform == .tencent ? Color(red: 0.08, green: 0.78, blue: 0.96) : Color.orange)
                    .frame(width: 40, height: 40)
                    .background(.white.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)

            Button {
                session.dismissPlayer(keepAudioInBackground: false)
            } label: {
                Image(systemName: "xmark")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 36, height: 36)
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
