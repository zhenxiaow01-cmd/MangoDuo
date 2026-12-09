import SwiftUI

/// GuoDuo/Netflix-inspired adaptive home view tailored for iPhone Duo's 7.6" inner display
/// and compact outer display, avoiding inner camera occlusions and the Duo floating side dock.
public struct HomeView: View {
    public let layout: DuoResolvedLayout
    @ObservedObject var dataService: MGTVDataService
    @ObservedObject var playbackSession: PlaybackSessionStore

    @State private var selectedChannel: MGTVChannel = MGTVChannel.defaults[0]
    @State private var currentPage: Int = 1

    /// Extra trailing clearance on iPhone Duo unfolded landscape so the system status ring
    /// and floating vertical tab dock never cover the rightmost cards.
    private var trailingInset: CGFloat {
        layout.posture == .innerLandscapeSplit ? 74 : 16
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    channelBar
                        .padding(.top, max(layout.topOcclusionInset > 0 ? 6 : 0, 0))

                    let shows = dataService.channelFeeds[selectedChannel.id] ?? []

                    if let hero = shows.first {
                        heroBanner(show: hero)
                            .padding(.leading, 16)
                            .padding(.trailing, trailingInset)
                    }

                    if !dataService.watchHistory.isEmpty && selectedChannel.id == "1000" {
                        continueWatchingStrip
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("\(selectedChannel.title)推荐")
                                .font(.title3.weight(.bold))
                            Spacer()
                            if dataService.isLoadingChannel {
                                ProgressView()
                                    .scaleEffect(0.85)
                            }
                        }
                        .padding(.leading, 16)
                        .padding(.trailing, trailingInset)

                        let gridCount = layout.posture == .innerLandscapeSplit
                            ? max(4, layout.recommendedGridColumns - 1)
                            : layout.recommendedGridColumns
                        let columns = Array(
                            repeating: GridItem(.flexible(), spacing: 14),
                            count: gridCount
                        )

                        LazyVGrid(columns: columns, spacing: 18) {
                            ForEach(shows) { show in
                                Button {
                                    playbackSession.openShow(show)
                                } label: {
                                    PosterCardView(show: show)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.leading, 16)
                        .padding(.trailing, trailingInset)

                        Button {
                            currentPage += 1
                            Task {
                                await dataService.loadChannel(selectedChannel.id, page: currentPage)
                            }
                        } label: {
                            HStack {
                                Spacer()
                                Text("加载更多\(selectedChannel.title)")
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                            }
                            .padding(.vertical, 12)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .padding(.leading, 16)
                        .padding(.trailing, trailingInset)
                        .padding(.top, 4)
                    }
                }
                .padding(.bottom, 28)
            }
            .refreshable {
                currentPage = 1
                await dataService.loadChannel(selectedChannel.id, page: 1, forceRefresh: true)
            }
            .navigationTitle("芒多 · \(layout.posture.displayName)")
            .navigationBarTitleDisplayMode(layout.posture.isUnfoldedOrLarge ? .inline : .large)
            .task {
                await dataService.loadChannel(selectedChannel.id, page: 1)
            }
        }
    }

    private var channelBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(MGTVChannel.defaults) { channel in
                    let isSelected = channel == selectedChannel
                    Button {
                        selectedChannel = channel
                        currentPage = 1
                        Task {
                            await dataService.loadChannel(channel.id, page: 1)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: channel.iconSystemName)
                                .font(.caption)
                            Text(channel.title)
                                .font(.subheadline.weight(isSelected ? .bold : .medium))
                        }
                        .foregroundStyle(isSelected ? .white : .primary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(
                            isSelected
                                ? AnyShapeStyle(Color.orange.gradient)
                                : AnyShapeStyle(.ultraThinMaterial),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, trailingInset)
        }
    }

    private func heroBanner(show: MGTVShow) -> some View {
        let heroHeight: CGFloat = layout.posture.isUnfoldedOrLarge ? 230 : 190
        return Button {
            playbackSession.openShow(show)
        } label: {
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: heroHeight)
                .overlay {
                    CachedMGTVImage(urlString: show.bannerURL) {
                        LinearGradient(
                            colors: [Color.orange.opacity(0.65), Color.black.opacity(0.92)],
                            startPoint: .topTrailing,
                            endPoint: .bottomLeading
                        )
                    }
                }
                .clipped()
                .overlay {
                    LinearGradient(
                        colors: [.clear, .black.opacity(0.86)],
                        startPoint: .center,
                        endPoint: .bottom
                    )
                }
                .overlay(alignment: .bottomLeading) {
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 6) {
                            if !show.badgeText.isEmpty {
                                Text(show.badgeText)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.orange, in: Capsule())
                            }
                            Text(show.title)
                                .font(.title2.weight(.bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            if !show.subtitle.isEmpty {
                                Text(show.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.88))
                                    .lineLimit(2)
                            }
                        }
                        Spacer(minLength: 12)
                        Label("立即播放", systemImage: "play.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(.white, in: Capsule())
                    }
                    .padding(18)
                }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var continueWatchingStrip: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("继续观看")
                .font(.headline)
                .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(dataService.watchHistory.prefix(8)) { record in
                        Button {
                            playbackSession.openShow(record.asShow(), resumeSeconds: record.positionSeconds)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "play.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(.orange)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(record.title)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                    Text("\(record.episodeTitle) · \(PlayerGestureOverlay.formatTime(record.positionSeconds))")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.leading, 16)
                .padding(.trailing, trailingInset)
            }
        }
    }
}
