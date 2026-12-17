import Combine
import Foundation

/// Aggregates Mango TV channel feeds, search, episodes, comments, watch history, and favorites
/// using direct native `URLSession` requests (zero CORS failures) + shared login cookies.
@MainActor
public final class MGTVDataService: ObservableObject {
    public static let shared = MGTVDataService()

    @Published public var channelFeeds: [String: [MGTVShow]] = [:]
    @Published public var channelSubGenres: [String: [MGTVSubGenre]] = [:]
    @Published public var watchHistory: [MGTVWatchRecord] = []
    @Published public var episodeProgressMap: [String: Double] = [:]
    @Published public var episodePositionMap: [String: Double] = [:]
    @Published public var favorites: [MGTVShow] = []
    @Published public var searchHistory: [String] = []
    @Published public var isLoadingChannel: Bool = false
    @Published public var lastErrorMessage: String? = nil

    private let api: MGTVNativeAPI
    private let tencentAPI: TencentVideoAPI
    private let historyKey = "md.watchHistory.v1"
    private let episodeProgressKey = "md.episodeProgress.v1"
    private let episodePositionKey = "md.episodePosition.v1"
    private let favoritesKey = "md.favorites.v1"
    private let searchKey = "md.searchHistory.v1"

    public init(api: MGTVNativeAPI = .shared, tencentAPI: TencentVideoAPI = .shared) {
        self.api = api
        self.tencentAPI = tencentAPI
        loadLocalState()
    }

    public func feedKey(platform: MediaPlatform = .mgtv, channelId: String, sort: MGTVFeedSort, kindId: String = "a1") -> String {
        let effectiveKind = kindId.isEmpty ? "a1" : kindId
        return "\(platform.rawValue)-\(channelId)-\(sort.rawValue)-\(effectiveKind)"
    }

    public func subGenres(for channelId: String, platform: MediaPlatform = .mgtv) -> [MGTVSubGenre] {
        channelSubGenres["\(platform.rawValue)-\(channelId)"] ?? [.all]
    }

    public func loadSubGenresIfNeeded(for channelId: String, platform: MediaPlatform = .mgtv) async {
        let subKey = "\(platform.rawValue)-\(channelId)"
        if let existing = channelSubGenres[subKey], existing.count > 1 {
            return
        }
        switch platform {
        case .mgtv:
            guard channelId != "1000" else { return }
            if let loaded = try? await api.fetchChannelSubGenres(channelId: channelId), !loaded.isEmpty {
                channelSubGenres[subKey] = loaded
            }
        case .tencent:
            // Tencent Video sub-genres arrive alongside `loadChannel`, so this is automatically populated.
            break
        }
    }

    public func shows(for channelId: String, sort: MGTVFeedSort = .hot, kindId: String = "a1", platform: MediaPlatform = .mgtv) -> [MGTVShow] {
        channelFeeds[feedKey(platform: platform, channelId: channelId, sort: sort, kindId: kindId)] ?? []
    }

    /// Returns same-platform related recommendations for the Single-Movie Cinema Detail card.
    public func relatedShows(for show: MGTVShow, limit: Int = 6) -> [MGTVShow] {
        let preferredPool = shows(for: show.channelId, sort: .hot, platform: show.platform)
        let fallbackPool = channelFeeds.values.flatMap { $0 }.filter { $0.platform == show.platform }
        var seen: Set<String> = [show.clipId]
        var result: [MGTVShow] = []
        for candidate in (preferredPool + fallbackPool) {
            guard !candidate.clipId.isEmpty, seen.insert(candidate.clipId).inserted else { continue }
            result.append(candidate)
            if result.count >= limit { break }
        }
        return result
    }

    public func loadChannel(
        _ channelId: String,
        sort: MGTVFeedSort = .hot,
        kindId: String = "a1",
        page: Int = 1,
        forceRefresh: Bool = false,
        platform: MediaPlatform = .mgtv
    ) async {
        let key = feedKey(platform: platform, channelId: channelId, sort: sort, kindId: kindId)
        if !forceRefresh, page == 1, let cached = channelFeeds[key], !cached.isEmpty {
            return
        }
        isLoadingChannel = true
        lastErrorMessage = nil
        defer { isLoadingChannel = false }

        do {
            let parsed: [MGTVShow]
            switch platform {
            case .mgtv:
                parsed = try await api.fetchChannelFeed(channelId: channelId, sort: sort, kindId: kindId, page: page)
            case .tencent:
                let result = try await tencentAPI.fetchChannelFeed(channelId: channelId, sort: sort, kindId: kindId, page: page)
                parsed = result.shows
                if result.subGenres.count > 1 {
                    channelSubGenres["\(platform.rawValue)-\(channelId)"] = result.subGenres
                }
            }

            if page == 1 {
                if !parsed.isEmpty {
                    channelFeeds[key] = parsed
                } else if platform == .mgtv {
                    channelFeeds[key] = Self.fallbackFeaturedShows(channelId: channelId)
                }
            } else {
                var current = channelFeeds[key] ?? []
                let existingIds = Set(current.map(\.id))
                current.append(contentsOf: parsed.filter { !existingIds.contains($0.id) })
                channelFeeds[key] = current
            }
        } catch {
            lastErrorMessage = "拉取\(platform.displayName)内容失败：\(error.localizedDescription)"
            if (channelFeeds[key] ?? []).isEmpty && platform == .mgtv {
                channelFeeds[key] = Self.fallbackFeaturedShows(channelId: channelId)
            }
        }
    }

    /// Dual-platform concurrent search across Mango TV and Tencent Video (or filtered to a single platform).
    public func search(keyword: String, platformFilter: MediaPlatform? = nil, page: Int = 1) async -> [MGTVShow] {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        recordSearchKeyword(trimmed)

        async let mgtvTask: [MGTVShow] = {
            guard platformFilter == nil || platformFilter == .mgtv else { return [] }
            return (try? await self.api.search(keyword: trimmed)) ?? []
        }()
        async let tencentTask: [MGTVShow] = {
            guard platformFilter == nil || platformFilter == .tencent else { return [] }
            return (try? await self.tencentAPI.search(keyword: trimmed)) ?? []
        }()

        let (mgtvResults, tencentResults) = await (mgtvTask, tencentTask)

        // Interleave results cleanly when searching both platforms so both show up above the fold!
        var combined: [MGTVShow] = []
        var seen: Set<String> = []
        let maxCount = max(mgtvResults.count, tencentResults.count)
        for i in 0..<maxCount {
            if i < mgtvResults.count, seen.insert(mgtvResults[i].id).inserted {
                combined.append(mgtvResults[i])
            }
            if i < tencentResults.count, seen.insert(tencentResults[i].id).inserted {
                combined.append(tencentResults[i])
            }
        }
        if !combined.isEmpty {
            return combined
        }

        // Local fuzzy fallback across already-loaded channel feeds so users never hit an empty page.
        let allLoaded = channelFeeds.values.flatMap { $0 }
        return allLoaded.filter { show in
            if let filter = platformFilter, show.platform != filter { return false }
            guard show.title.localizedCaseInsensitiveContains(trimmed) ||
                  show.subtitle.localizedCaseInsensitiveContains(trimmed) else { return false }
            return seen.insert(show.id).inserted
        }
    }

    public func fetchEpisodesPage(clipId: String, videoId: String, page: Int = 1, platform: MediaPlatform = .mgtv) async -> MGTVEpisodePage {
        do {
            switch platform {
            case .mgtv:
                return try await api.fetchEpisodesPage(clipId: clipId, videoId: videoId, page: page)
            case .tencent:
                return try await tencentAPI.fetchEpisodesPage(cid: clipId, page: page)
            }
        } catch {
            return MGTVEpisodePage(episodes: [], hasMore: false)
        }
    }

    public func fetchEpisodes(clipId: String, videoId: String, page: Int = 1, size: Int = 30, platform: MediaPlatform = .mgtv) async -> [MGTVEpisode] {
        await fetchEpisodesPage(clipId: clipId, videoId: videoId, page: page, platform: platform).episodes
    }

    public func fetchComments(videoId: String, page: Int = 1, platform: MediaPlatform = .mgtv) async -> [MGTVComment] {
        guard platform == .mgtv else { return [] }
        do {
            return try await api.fetchComments(videoId: videoId, page: page)
        } catch {
            return []
        }
    }

    public func resolvePlayback(clipId: String, videoId: String, title: String, platform: MediaPlatform = .mgtv) async -> MGTVResolvedPlayback {
        switch platform {
        case .mgtv:
            return await api.resolvePlayback(clipId: clipId, videoId: videoId, title: title)
        case .tencent:
            return await tencentAPI.resolvePlayback(cid: clipId, vid: videoId, title: title)
        }
    }

    public func saveWatchProgress(_ record: MGTVWatchRecord) {
        watchHistory.removeAll { $0.id == record.id }
        watchHistory.insert(record, at: 0)
        if watchHistory.count > 60 {
            watchHistory = Array(watchHistory.prefix(60))
        }
        if !record.videoId.isEmpty && record.durationSeconds > 1 {
            episodeProgressMap[record.videoId] = record.progressFraction
            episodePositionMap[record.videoId] = record.positionSeconds
        }
        persistLocalState()
    }

    public func progressFraction(forVideoId videoId: String) -> Double {
        episodeProgressMap[videoId] ?? 0
    }

    public func resumePosition(forVideoId videoId: String) -> Double {
        let frac = episodeProgressMap[videoId] ?? 0
        guard frac > 0.03 && frac < 0.95 else { return 0 }
        return episodePositionMap[videoId] ?? 0
    }

    public func lastWatchedRecord(forClipId clipId: String) -> MGTVWatchRecord? {
        guard !clipId.isEmpty else { return nil }
        return watchHistory.first(where: { $0.clipId == clipId })
    }

    public func toggleFavorite(_ show: MGTVShow) {
        if let idx = favorites.firstIndex(where: { $0.clipId == show.clipId && $0.platform == show.platform && !show.clipId.isEmpty }) {
            favorites.remove(at: idx)
        } else {
            favorites.insert(show, at: 0)
        }
        persistLocalState()
    }

    public func isFavorite(_ show: MGTVShow) -> Bool {
        favorites.contains { $0.clipId == show.clipId && $0.platform == show.platform && !show.clipId.isEmpty }
    }

    public func removeWatchRecord(_ record: MGTVWatchRecord) {
        watchHistory.removeAll { $0.id == record.id }
        persistLocalState()
    }

    public func clearWatchHistory() {
        watchHistory.removeAll()
        persistLocalState()
    }

    public func clearSearchHistory() {
        searchHistory.removeAll()
        persistLocalState()
    }

    private func recordSearchKeyword(_ keyword: String) {
        searchHistory.removeAll { $0 == keyword }
        searchHistory.insert(keyword, at: 0)
        if searchHistory.count > 16 {
            searchHistory = Array(searchHistory.prefix(16))
        }
        persistLocalState()
    }

    private func loadLocalState() {
        let ud = UserDefaults.standard
        if let d = ud.data(forKey: historyKey), let items = try? JSONDecoder().decode([MGTVWatchRecord].self, from: d) {
            watchHistory = items
        }
        if let d = ud.data(forKey: episodeProgressKey), let map = try? JSONDecoder().decode([String: Double].self, from: d) {
            episodeProgressMap = map
        }
        if let d = ud.data(forKey: episodePositionKey), let map = try? JSONDecoder().decode([String: Double].self, from: d) {
            episodePositionMap = map
        }
        if let d = ud.data(forKey: favoritesKey), let items = try? JSONDecoder().decode([MGTVShow].self, from: d) {
            favorites = items
        }
        searchHistory = ud.stringArray(forKey: searchKey) ?? []
    }

    private func persistLocalState() {
        let ud = UserDefaults.standard
        if let d = try? JSONEncoder().encode(watchHistory) { ud.set(d, forKey: historyKey) }
        if let d = try? JSONEncoder().encode(episodeProgressMap) { ud.set(d, forKey: episodeProgressKey) }
        if let d = try? JSONEncoder().encode(episodePositionMap) { ud.set(d, forKey: episodePositionKey) }
        if let d = try? JSONEncoder().encode(favorites) { ud.set(d, forKey: favoritesKey) }
        ud.set(searchHistory, forKey: searchKey)
    }

    public static func fallbackFeaturedShows(channelId: String) -> [MGTVShow] {
        [
            MGTVShow(
                clipId: "914227",
                videoId: "24786521",
                title: "后会友期",
                subtitle: "友情治愈纪实类真人秀",
                coverURL: "https://0img.hitv.com/preview/sp_images/2026/10/13/202610131702582487271.jpg",
                badgeText: "热播",
                score: "",
                updateInfo: "每周更新",
                channelId: channelId
            ),
            MGTVShow(
                clipId: "822501",
                videoId: "24677145",
                title: "你好，星期六 2026",
                subtitle: "周末解压必备 · 展开横屏边看边刷评论",
                coverURL: "https://1img.hitv.com/preview/sp_images/2026/07/11/202607112130119688111.jpg",
                badgeText: "综艺",
                score: "",
                updateInfo: "每周六更新",
                channelId: channelId
            )
        ]
    }
}
