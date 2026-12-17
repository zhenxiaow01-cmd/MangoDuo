import SwiftUI

/// Refreshed YingDuo (映多) dual-platform adaptive cinema home screen tailored for iPhone Duo's
/// 7.6" unfolded inner display and one-handed folded outer display.
/// Supports seamless Mango TV + Tencent Video switching, live sub-genre filters,
/// upper-third safe Hero cinema banners, Continue Watching thumbnails, and Top 10 shelf.
public struct HomeView: View {
    public let layout: DuoResolvedLayout
    @ObservedObject var dataService: MGTVDataService
    @ObservedObject var playbackSession: PlaybackSessionStore

    @State private var selectedPlatform: MediaPlatform = .mgtv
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

    private var platformAccent: Color {
        selectedPlatform == .tencent
            ? Color(red: 0.08, green: 0.78, blue: 0.96)
            : Color(red: 1.0, green: 0.50, blue: 0.12)
    }

    private var platformGradient: LinearGradient {
        if selectedPlatform == .tencent {
            return LinearGradient(
                colors: [Color(red: 0.06, green: 0.72, blue: 1.0), Color(red: 0.10, green: 0.84, blue: 0.68)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        } else {
            return LinearGradient(
                colors: [Color(red: 1.0, green: 0.54, blue: 0.14), Color(red: 0.95, green: 0.30, blue: 0.06)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private var availableChannels: [MGTVChannel] {
        MGTVChannel.channels(for: selectedPlatform)
    }

    public var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                // Soft ambient aurora glow that smoothly shifts between Mango Amber & Tencent Cyan
                LinearGradient(
                    stops: [
                        .init(color: platformAccent.opacity(0.20), location: 0.0),
                        .init(color: platformAccent.opacity(0.05), location: 0.28),
                        .init(color: Color.clear, location: 0.58)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 0.35), value: selectedPlatform)

                ScrollView {
                    VStack(alignment: .leading, spacing: isOuterCompact ? 15 : 22) {
                        brandAndPlatformHeader

                        VStack(alignment: .leading, spacing: 9) {
                            channelBar
                            if selectedPlatform == .tencent || selectedChannel.id != "1000" {
                                subGenreBar
                            }
                            sortBar
                        }

                        let shows = dataService.shows(
                            for: selectedChannel.id,
                            sort: selectedSort,
                            kindId: selectedSubGenre.tagId,
                            platform: selectedPlatform
                        )

                        if let hero = shows.first {
                            heroBanner(show: hero)
                                .padding(.leading, 16)
                                .padding(.trailing, trailingInset)
                        } else if dataService.isLoadingChannel {
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .fill(Color.secondary.opacity(0.14))
                                .frame(height: isOuterCompact ? 192 : 268)
                                .overlay(ProgressView("正在同步\(selectedPlatform.displayName)片库..."))
                                .padding(.leading, 16)
                                .padding(.trailing, trailingInset)
                        }

                        if !dataService.watchHistory.isEmpty {
                            continueWatchingStrip
                        }

                        if selectedSort == .hot && shows.count >= 5 {
                            topTenShelf(shows: Array(shows.prefix(10)))
                        }

                        VStack(alignment: .leading, spacing: 14) {
                            HStack(alignment: .center, spacing: 8) {
                                Capsule()
                                    .fill(platformGradient)
                                    .frame(width: 4, height: 18)

                                let sectionHeader = selectedSubGenre.tagId == "a1"
                                    ? "\(selectedPlatform.displayName) · \(selectedChannel.title)"
                                    : "\(selectedChannel.title) · \(selectedSubGenre.tagName)"
                                Text(sectionHeader)
                                    .font(isOuterCompact ? .headline.weight(.bold) : .title3.weight(.bold))

                                Text(selectedSort.title)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(platformAccent)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(platformAccent.opacity(0.14), in: Capsule())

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
                                repeating: GridItem(.flexible(), spacing: isOuterCompact ? 11 : 15),
                                count: gridCount
                            )

                            LazyVGrid(columns: columns, spacing: isOuterCompact ? 15 : 20) {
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

                            if !shows.isEmpty {
                                Button {
                                    currentPage += 1
                                    Task {
                                        await dataService.loadChannel(
                                            selectedChannel.id,
                                            sort: selectedSort,
                                            kindId: selectedSubGenre.tagId,
                                            page: currentPage,
                                            platform: selectedPlatform
                                        )
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Spacer()
                                        Image(systemName: "plus.circle.fill")
                                            .foregroundStyle(platformAccent)
                                        Text("加载更多\(selectedChannel.title)")
                                            .font(.subheadline.weight(.semibold))
                                        Spacer()
                                    }
                                    .padding(.vertical, 13)
                                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                                            .strokeBorder(.white.opacity(0.12), lineWidth: 0.8)
                                    )
                                }
                                .buttonStyle(.plain)
                                .padding(.leading, 16)
                                .padding(.trailing, trailingInset)
                                .padding(.top, 4)
                            }
                        }
                    }
                    .padding(.top, max(layout.topOcclusionInset > 0 ? 6 : 8, 8))
                    .padding(.bottom, playbackSession.isMinimizedMiniPlayer ? 98 : 30)
                }
                .refreshable {
                    currentPage = 1
                    await dataService.loadChannel(
                        selectedChannel.id,
                        sort: selectedSort,
                        kindId: selectedSubGenre.tagId,
                        page: 1,
                        forceRefresh: true,
                        platform: selectedPlatform
                    )
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .task {
                await dataService.loadChannel(
                    selectedChannel.id,
                    sort: selectedSort,
                    kindId: selectedSubGenre.tagId,
                    page: 1,
                    platform: selectedPlatform
                )
            }
        }
    }

    /// Custom Apple TV+ inspired brand header with one-tap Mango TV <-> Tencent Video switcher.
    private var brandAndPlatformHeader: some View {
        HStack(spacing: 12) {
            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(platformGradient)
                    .frame(width: 28, height: 28)
                    .overlay(
                        Image(systemName: "play.fill")
                            .font(.system(size: 12, weight: .black))
                            .foregroundStyle(.white)
                            .offset(x: 1)
                    )
                    .shadow(color: platformAccent.opacity(0.45), radius: 6, x: 0, y: 2)

                Text("映多")
                    .font(.title2.weight(.heavy))
            }

            // Dual-platform switcher pill
            HStack(spacing: 4) {
                ForEach(MediaPlatform.allCases) { platform in
                    let isSelected = selectedPlatform == platform
                    Button {
                        switchPlatform(to: platform)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: platform.iconSystemName)
                                .font(.system(size: 11, weight: .bold))
                            Text(platform.displayName)
                                .font(.caption.weight(isSelected ? .bold : .medium))
                        }
                        .foregroundStyle(isSelected ? Color.white : Color.secondary)
                        .padding(.horizontal, isOuterCompact ? 10 : 13)
                        .padding(.vertical, 7)
                        .background {
                            if isSelected {
                                Capsule().fill(platformGradient)
                            } else {
                                Capsule().fill(Color.clear)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.8))

            Spacer(minLength: 4)

            Button {
                let pool = dataService.shows(
                    for: selectedChannel.id,
                    sort: selectedSort,
                    kindId: selectedSubGenre.tagId,
                    platform: selectedPlatform
                )
                if let pick = pool.randomElement() {
                    playbackSession.openShow(pick)
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "shuffle")
                        .font(.caption.weight(.bold))
                    if !isOuterCompact {
                        Text("随便看看")
                            .font(.caption.weight(.semibold))
                    }
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, isOuterCompact ? 10 : 12)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.8))
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 16)
        .padding(.trailing, trailingInset)
    }

    private func switchPlatform(to platform: MediaPlatform) {
        guard platform != selectedPlatform else { return }
        let firstChannel = MGTVChannel.channels(for: platform)[0]
        withAnimation(.snappy(duration: 0.24)) {
            selectedPlatform = platform
            selectedChannel = firstChannel
            selectedSubGenre = .all
            currentPage = 1
        }
        Task {
            async let subLoad: Void = dataService.loadSubGenresIfNeeded(for: firstChannel.id, platform: platform)
            async let feedLoad: Void = dataService.loadChannel(
                firstChannel.id,
                sort: selectedSort,
                kindId: "a1",
                page: 1,
                platform: platform
            )
            _ = await (subLoad, feedLoad)
        }
    }

    private var channelBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(availableChannels) { channel in
                    let isSelected = channel == selectedChannel
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            selectedChannel = channel
                            selectedSubGenre = .all
                        }
                        currentPage = 1
                        Task {
                            async let subLoad: Void = dataService.loadSubGenresIfNeeded(for: channel.id, platform: selectedPlatform)
                            async let feedLoad: Void = dataService.loadChannel(
                                channel.id,
                                sort: selectedSort,
                                kindId: "a1",
                                page: 1,
                                platform: selectedPlatform
                            )
                            _ = await (subLoad, feedLoad)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: channel.iconSystemName)
                                .font(.caption2)
                            Text(channel.title)
                                .font(.subheadline.weight(isSelected ? .bold : .medium))
                        }
                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                        .padding(.horizontal, isOuterCompact ? 12 : 15)
                        .padding(.vertical, isOuterCompact ? 7 : 8)
                        .background(
                            isSelected ? AnyShapeStyle(platformGradient) : AnyShapeStyle(.ultraThinMaterial),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(isSelected ? Color.white.opacity(0.28) : Color.white.opacity(0.10), lineWidth: 0.75)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, trailingInset)
        }
    }

    private var subGenreBar: some View {
        let genres = dataService.subGenres(for: selectedChannel.id, platform: selectedPlatform)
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
                                        page: 1,
                                        platform: selectedPlatform
                                    )
                                }
                            } label: {
                                Text(genre.tagName)
                                    .font(.caption.weight(isSelected ? .bold : .medium))
                                    .foregroundStyle(isSelected ? Color.white : Color.secondary)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 5.5)
                                    .background(
                                        isSelected ? platformAccent.opacity(0.88) : Color.white.opacity(0.08),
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
                            page: 1,
                            platform: selectedPlatform
                        )
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: sort.iconSystemName)
                            .font(.system(size: 10, weight: .bold))
                        Text(sort.title)
                            .font(.caption.weight(isSelected ? .bold : .medium))
                    }
                    .foregroundStyle(isSelected ? platformAccent : Color.secondary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5.5)
                    .background(
                        isSelected ? platformAccent.opacity(0.16) : Color.white.opacity(0.06),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(isSelected ? platformAccent.opacity(0.45) : Color.clear, lineWidth: 0.8)
                    )
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.leading, 16)
        .padding(.trailing, trailingInset)
    }

    private func topTenShelf(shows: [MGTVShow]) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 7) {
                Text("TOP 10")
                    .font(.caption.weight(.black))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(platformGradient, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                Text("今日\(selectedPlatform.displayName)\(selectedChannel.title)热播榜")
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
                                    .font(.system(size: isOuterCompact ? 62 : 78, weight: .black, design: .rounded))
                                    .foregroundStyle(
                                        LinearGradient(
                                            colors: [.white.opacity(0.94), platformAccent.opacity(0.48)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .shadow(color: .black.opacity(0.82), radius: 3, x: 1, y: 1)
                                    .frame(minWidth: isOuterCompact ? 42 : 52, alignment: .trailing)
                                    .zIndex(1)

                                PosterCardView(show: show)
                                    .frame(width: isOuterCompact ? 114 : 130)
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
        let heroHeight: CGFloat = isOuterCompact ? 196 : 274
        let favored = dataService.isFavorite(show)

        return ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(platformAccent.opacity(0.22))
                .blur(radius: 26)
                .offset(y: 8)

            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: heroHeight)
                .overlay {
                    CachedMGTVImage(urlString: show.bannerURL, upperThirdCrop: true) {
                        LinearGradient(
                            colors: [platformAccent.opacity(0.55), Color.black.opacity(0.92)],
                            startPoint: .topTrailing,
                            endPoint: .bottomLeading
                        )
                    }
                }
                .clipped()
                .overlay {
                    LinearGradient(
                        stops: [
                            .init(color: .black.opacity(0.05), location: 0.0),
                            .init(color: .black.opacity(0.14), location: 0.36),
                            .init(color: .black.opacity(0.48), location: 0.64),
                            .init(color: .black.opacity(0.80), location: 0.86),
                            .init(color: .black.opacity(0.95), location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 6) {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(platformAccent)
                                .frame(width: 6, height: 6)
                            Text(show.platform.displayName)
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.58), in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.7))

                        if !show.year.isEmpty {
                            Text(show.year)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.9))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.black.opacity(0.50), in: Capsule())
                        }
                    }
                    .padding(14)
                }
                .overlay(alignment: .bottomLeading) {
                    HStack(alignment: .bottom, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                if !show.badgeText.isEmpty {
                                    Text(show.badgeText)
                                        .font(.system(size: 10, weight: .heavy))
                                        .foregroundStyle(.black)
                                        .padding(.horizontal, 7.5)
                                        .padding(.vertical, 3)
                                        .background(Color(red: 0.99, green: 0.82, blue: 0.36), in: Capsule())
                                }
                                if !show.updateInfo.isEmpty {
                                    Text(show.updateInfo)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.white.opacity(0.88))
                                }
                            }
                            Text(show.title)
                                .font(isOuterCompact ? .title3.weight(.heavy) : .title.weight(.heavy))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            if !show.subtitle.isEmpty {
                                Text(show.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.84))
                                    .lineLimit(isOuterCompact ? 1 : 2)
                            }
                        }

                        Spacer(minLength: 6)

                        HStack(spacing: 9) {
                            Button {
                                dataService.toggleFavorite(show)
                            } label: {
                                Image(systemName: favored ? "bookmark.fill" : "bookmark")
                                    .font(.callout.weight(.semibold))
                                    .foregroundStyle(favored ? platformAccent : Color.white)
                                    .frame(width: 42, height: 42)
                                    .background(Color.black.opacity(0.46), in: Circle())
                                    .overlay(Circle().strokeBorder(.white.opacity(0.24), lineWidth: 0.85))
                            }
                            .buttonStyle(.plain)

                            Button {
                                playbackSession.openShow(show)
                            } label: {
                                Label(isOuterCompact ? "播放" : "立即播放", systemImage: "play.fill")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, isOuterCompact ? 15 : 20)
                                    .padding(.vertical, 11)
                                    .background(.white, in: Capsule())
                                    .shadow(color: .black.opacity(0.3), radius: 8, x: 0, y: 3)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(isOuterCompact ? 15 : 20)
                }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(.white.opacity(0.18), lineWidth: 0.9)
                )
                .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .onTapGesture {
                    playbackSession.openShow(show)
                }
        }
    }

    private var continueWatchingStrip: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("继续观看")
                .font(.headline.weight(.bold))
                .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(dataService.watchHistory.prefix(8)) { record in
                        let recAccent: Color = record.platform == .tencent
                            ? Color(red: 0.08, green: 0.78, blue: 0.96)
                            : Color.orange
                        Button {
                            playbackSession.openShow(record.asShow(), resumeSeconds: record.positionSeconds)
                        } label: {
                            HStack(spacing: 10) {
                                ZStack(alignment: .bottomLeading) {
                                    Color.clear
                                        .frame(width: 82, height: 52)
                                        .overlay {
                                            CachedMGTVImage(urlString: record.coverURL) {
                                                recAccent.opacity(0.32)
                                            }
                                        }
                                        .clipped()
                                        .overlay(
                                            Image(systemName: "play.fill")
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(.white)
                                                .padding(6)
                                                .background(Color.black.opacity(0.5), in: Circle())
                                        )
                                        .overlay(alignment: .bottomLeading) {
                                            if record.progressFraction > 0.01 {
                                                GeometryReader { g in
                                                    ZStack(alignment: .leading) {
                                                        Rectangle().fill(.white.opacity(0.28))
                                                        Rectangle()
                                                            .fill(recAccent)
                                                            .frame(width: g.size.width * record.progressFraction)
                                                    }
                                                }
                                                .frame(height: 3)
                                            }
                                        }
                                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                }

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 5) {
                                        Text(record.platform.shortBadge)
                                            .font(.system(size: 9, weight: .heavy))
                                            .foregroundStyle(.black)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1.5)
                                            .background(recAccent, in: Capsule())
                                        Text(record.title)
                                            .font(.subheadline.weight(.semibold))
                                            .lineLimit(1)
                                    }
                                    Text(
                                        record.positionSeconds > 5
                                            ? "\(record.episodeTitle) · \(PlayerGestureOverlay.formatTime(record.positionSeconds))"
                                            : record.episodeTitle
                                    )
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                }
                                .frame(maxWidth: 148, alignment: .leading)
                            }
                            .padding(8)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(.white.opacity(0.12), lineWidth: 0.75)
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
