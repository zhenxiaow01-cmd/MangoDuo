import SwiftUI

/// GuoDuo / Netflix inspired adaptive home view tailored for iPhone Duo's
/// 7.6" unfolded inner display and one-handed folded outer display.
/// Includes real-time Hot/Latest/TopRated sorting, Netflix-style Top 10 numbered shelf,
/// and Netflix-style "Play Something" (随便看看) random launcher.
public struct HomeView: View {
    public let layout: DuoResolvedLayout
    @ObservedObject var dataService: MGTVDataService
    @ObservedObject var playbackSession: PlaybackSessionStore

    @State private var selectedChannel: MGTVChannel = MGTVChannel.defaults[0]
    @State private var selectedSubGenre: MGTVSubGenre = .all
    @State private var selectedSort: MGTVFeedSort = .hot
    @State private var currentPage: Int = 1

    private var trailingInset: CGFloat {
        layout.posture == .innerLandscapeSplit ? 74 : 16
    }

    private var isOuterCompact: Bool {
        layout.posture == .outerCompact
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: isOuterCompact ? 14 : 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        channelBar
                        if selectedChannel.id != "1000" {
                            subGenreBar
                        }
                        sortBar
                    }
                    .padding(.top, max(layout.topOcclusionInset > 0 ? 4 : 0, 0))

                    let shows = dataService.shows(for: selectedChannel.id, sort: selectedSort, kindId: selectedSubGenre.tagId)

                    if let hero = shows.first {
                        heroBanner(show: hero)
                            .padding(.leading, 16)
                            .padding(.trailing, trailingInset)
                    }

                    if !dataService.watchHistory.isEmpty && selectedChannel.id == "1000" {
                        continueWatchingStrip
                    }

                    // Netflix-style "今日热播 Top 10" giant outlined numeral shelf on Hot sort
                    if selectedSort == .hot && shows.count >= 5 {
                        topTenShelf(shows: Array(shows.prefix(10)))
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            let sectionHeader = selectedSubGenre.tagId == "a1"
                                ? "\(selectedChannel.title) · \(selectedSort.title)"
                                : "\(selectedChannel.title) · \(selectedSubGenre.tagName) · \(selectedSort.title)"
                            Text(sectionHeader)
                                .font(isOuterCompact ? .headline.weight(.bold) : .title3.weight(.bold))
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
                            repeating: GridItem(.flexible(), spacing: isOuterCompact ? 11 : 14),
                            count: gridCount
                        )

                        LazyVGrid(columns: columns, spacing: isOuterCompact ? 14 : 18) {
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
                                await dataService.loadChannel(
                                    selectedChannel.id,
                                    sort: selectedSort,
                                    kindId: selectedSubGenre.tagId,
                                    page: currentPage
                                )
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Spacer()
                                Image(systemName: "plus.circle")
                                Text("加载更多\(selectedChannel.title)")
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                            }
                            .padding(.vertical, 12)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .strokeBorder(.white.opacity(0.1), lineWidth: 0.7)
                            )
                        }
                        .padding(.leading, 16)
                        .padding(.trailing, trailingInset)
                        .padding(.top, 4)
                    }
                }
                .padding(.bottom, playbackSession.isMinimizedMiniPlayer ? 92 : 28)
            }
            .refreshable {
                currentPage = 1
                await dataService.loadChannel(
                    selectedChannel.id,
                    sort: selectedSort,
                    kindId: selectedSubGenre.tagId,
                    page: 1,
                    forceRefresh: true
                )
            }
            .navigationTitle(isOuterCompact ? "芒多" : "芒多 · \(layout.posture.displayName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        let pool = dataService.shows(for: selectedChannel.id, sort: selectedSort, kindId: selectedSubGenre.tagId)
                        if let pick = pool.randomElement() {
                            playbackSession.openShow(pick)
                        }
                    } label: {
                        Label("随便看看", systemImage: "shuffle")
                            .font(.caption.weight(.semibold))
                    }
                }
            }
            .task {
                await dataService.loadChannel(selectedChannel.id, sort: selectedSort, kindId: selectedSubGenre.tagId, page: 1)
            }
        }
    }

    private var channelBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(MGTVChannel.defaults) { channel in
                    let isSelected = channel == selectedChannel
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            selectedChannel = channel
                            selectedSubGenre = .all
                        }
                        currentPage = 1
                        Task {
                            async let subLoad: Void = dataService.loadSubGenresIfNeeded(for: channel.id)
                            async let feedLoad: Void = dataService.loadChannel(channel.id, sort: selectedSort, kindId: "a1", page: 1)
                            _ = await (subLoad, feedLoad)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: channel.iconSystemName)
                                .font(.caption2)
                            Text(channel.title)
                                .font(.subheadline.weight(isSelected ? .bold : .medium))
                        }
                        .foregroundStyle(isSelected ? .white : .primary)
                        .padding(.horizontal, isOuterCompact ? 12 : 14)
                        .padding(.vertical, isOuterCompact ? 7 : 8)
                        .background(
                            isSelected
                                ? AnyShapeStyle(
                                    LinearGradient(
                                        colors: [Color(red: 1.0, green: 0.50, blue: 0.12), Color(red: 0.94, green: 0.32, blue: 0.06)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                : AnyShapeStyle(.ultraThinMaterial),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(isSelected ? .white.opacity(0.25) : .white.opacity(0.1), lineWidth: 0.7)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, trailingInset)
        }
    }

    /// Inline secondary genre/category filter bar inspired by MarcoMovie v0.8.12 (`大分类 · 二级分类`).
    private var subGenreBar: some View {
        let genres = dataService.subGenres(for: selectedChannel.id)
        return Group {
            if genres.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(genres) { genre in
                            let isSelected = genre.tagId == selectedSubGenre.tagId
                            Button {
                                withAnimation(.snappy(duration: 0.18)) {
                                    selectedSubGenre = genre
                                }
                                currentPage = 1
                                Task {
                                    await dataService.loadChannel(
                                        selectedChannel.id,
                                        sort: selectedSort,
                                        kindId: genre.tagId,
                                        page: 1
                                    )
                                }
                            } label: {
                                Text(genre.tagName)
                                    .font(.caption.weight(isSelected ? .bold : .medium))
                                    .foregroundStyle(isSelected ? Color.white : Color.secondary)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 5)
                                    .background(
                                        isSelected ? Color.orange.opacity(0.85) : Color.white.opacity(0.08),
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
        }
    }

    private var sortBar: some View {
        HStack(spacing: 8) {
            ForEach(MGTVFeedSort.allCases) { sort in
                let isSelected = selectedSort == sort
                Button {
                    withAnimation(.snappy(duration: 0.18)) {
                        selectedSort = sort
                    }
                    currentPage = 1
                    Task {
                        await dataService.loadChannel(
                            selectedChannel.id,
                            sort: sort,
                            kindId: selectedSubGenre.tagId,
                            page: 1
                        )
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: sort.iconSystemName)
                            .font(.system(size: 10, weight: .bold))
                        Text(sort.title)
                            .font(.caption.weight(isSelected ? .bold : .medium))
                    }
                    .foregroundStyle(isSelected ? .orange : .secondary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(
                        isSelected ? Color.orange.opacity(0.16) : Color.white.opacity(0.06),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(isSelected ? Color.orange.opacity(0.45) : Color.clear, lineWidth: 0.8)
                    )
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.leading, 16)
        .padding(.trailing, trailingInset)
    }

    /// Netflix-inspired "今日热播 Top 10" shelf with big bold rank numerals beside vertical posters.
    private func topTenShelf(shows: [MGTVShow]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("TOP 10")
                    .font(.caption.weight(.black))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.red.gradient, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                Text("今日\(selectedChannel.title)热播榜")
                    .font(.headline.weight(.bold))
            }
            .padding(.leading, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(Array(shows.enumerated()), id: \.element.id) { index, show in
                        Button {
                            playbackSession.openShow(show)
                        } label: {
                            HStack(alignment: .bottom, spacing: -14) {
                                Text("\(index + 1)")
                                    .font(.system(size: isOuterCompact ? 62 : 76, weight: .black, design: .rounded))
                                    .foregroundStyle(
                                        LinearGradient(
                                            colors: [.white.opacity(0.9), .orange.opacity(0.45)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .shadow(color: .black.opacity(0.8), radius: 2, x: 1, y: 1)
                                    .frame(minWidth: isOuterCompact ? 42 : 52, alignment: .trailing)
                                    .zIndex(1)

                                PosterCardView(show: show)
                                    .frame(width: isOuterCompact ? 112 : 126)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.leading, 12)
                .padding(.trailing, trailingInset)
            }
        }
    }

    private func heroBanner(show: MGTVShow) -> some View {
        let heroHeight: CGFloat = isOuterCompact ? 182 : 260
        let favored = dataService.isFavorite(show)

        return ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.orange.opacity(0.18))
                .blur(radius: 22)
                .offset(y: 6)

            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: heroHeight)
                .overlay {
                    CachedMGTVImage(urlString: show.bannerURL, upperThirdCrop: true) {
                        LinearGradient(
                            colors: [Color.orange.opacity(0.6), Color.black.opacity(0.92)],
                            startPoint: .topTrailing,
                            endPoint: .bottomLeading
                        )
                    }
                }
                .clipped()
                .overlay {
                    // Multi-stop smooth narrative scrim eliminating hard horizontal divider edges.
                    LinearGradient(
                        stops: [
                            .init(color: .black.opacity(0.05), location: 0.0),
                            .init(color: .black.opacity(0.12), location: 0.34),
                            .init(color: .black.opacity(0.42), location: 0.62),
                            .init(color: .black.opacity(0.76), location: 0.84),
                            .init(color: .black.opacity(0.93), location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .overlay(alignment: .bottomLeading) {
                    HStack(alignment: .bottom, spacing: 10) {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                if !show.badgeText.isEmpty {
                                    Text(show.badgeText)
                                        .font(.system(size: 10, weight: .heavy))
                                        .foregroundStyle(.black)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2.5)
                                        .background(Color(red: 0.99, green: 0.80, blue: 0.34), in: Capsule())
                                }
                                if !show.updateInfo.isEmpty {
                                    Text(show.updateInfo)
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(.white.opacity(0.85))
                                }
                            }
                            Text(show.title)
                                .font(isOuterCompact ? .title3.weight(.bold) : .title2.weight(.bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            if !show.subtitle.isEmpty {
                                Text(show.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.82))
                                    .lineLimit(isOuterCompact ? 1 : 2)
                            }
                        }

                        Spacer(minLength: 6)

                        HStack(spacing: 8) {
                            Button {
                                dataService.toggleFavorite(show)
                            } label: {
                                Image(systemName: favored ? "bookmark.fill" : "bookmark")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(favored ? .orange : .white)
                                    .frame(width: 38, height: 38)
                                    .background(.ultraThinMaterial, in: Circle())
                                    .overlay(Circle().strokeBorder(.white.opacity(0.2), lineWidth: 0.8))
                            }
                            .buttonStyle(.plain)

                            Button {
                                playbackSession.openShow(show)
                            } label: {
                                Label(isOuterCompact ? "播放" : "立即播放", systemImage: "play.fill")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, isOuterCompact ? 14 : 18)
                                    .padding(.vertical, 10)
                                    .background(.white, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(isOuterCompact ? 14 : 18)
                }
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(.white.opacity(0.16), lineWidth: 0.9)
                )
                .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .onTapGesture {
                    playbackSession.openShow(show)
                }
        }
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
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .strokeBorder(.white.opacity(0.1), lineWidth: 0.7)
                            )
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
