import Combine
import Foundation

/// Aggregates Mango TV channel feeds, search, episodes, comments, watch history, and favorites.
@MainActor
public final class MGTVDataService: ObservableObject {
    public static let shared = MGTVDataService()

    @Published public var channelFeeds: [String: [MGTVShow]] = [:]
    @Published public var watchHistory: [MGTVWatchRecord] = []
    @Published public var favorites: [MGTVShow] = []
    @Published public var searchHistory: [String] = []
    @Published public var isLoadingChannel: Bool = false
    @Published public var lastErrorMessage: String? = nil

    private let bridge: MGTVWebBridge
    private let historyKey = "md.watchHistory.v1"
    private let favoritesKey = "md.favorites.v1"
    private let searchKey = "md.searchHistory.v1"

    public init(bridge: MGTVWebBridge = .shared) {
        self.bridge = bridge
        loadLocalState()
    }

    public func loadChannel(_ channelId: String, page: Int = 1, forceRefresh: Bool = false) async {
        if !forceRefresh, page == 1, let cached = channelFeeds[channelId], !cached.isEmpty {
            return
        }
        isLoadingChannel = true
        lastErrorMessage = nil
        defer { isLoadingChannel = false }

        do {
            let escapedId = Self.jsEscape(channelId)
            let data = try await bridge.callBridgeJSON("window.__MGTVBridge.fetchChannelFeed(\(escapedId), \(page))")
            let parsed = MGTVResponseParser.parseShows(from: data, fallbackChannelId: channelId)
            if page == 1 {
                channelFeeds[channelId] = parsed.isEmpty ? Self.fallbackFeaturedShows(channelId: channelId) : parsed
            } else {
                var current = channelFeeds[channelId] ?? []
                let existingIds = Set(current.map(\.id))
                current.append(contentsOf: parsed.filter { !existingIds.contains($0.id) })
                channelFeeds[channelId] = current
            }
        } catch {
            lastErrorMessage = "拉取频道内容失败：\(error.localizedDescription)"
            if (channelFeeds[channelId] ?? []).isEmpty {
                channelFeeds[channelId] = Self.fallbackFeaturedShows(channelId: channelId)
            }
        }
    }

    public func search(keyword: String, page: Int = 1) async -> [MGTVShow] {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        recordSearchKeyword(trimmed)

        do {
            let escaped = Self.jsEscape(trimmed)
            let data = try await bridge.callBridgeJSON("window.__MGTVBridge.search(\(escaped), \(page))")
            return MGTVResponseParser.parseShows(from: data)
        } catch {
            lastErrorMessage = "搜索失败：\(error.localizedDescription)"
            return []
        }
    }

    public func fetchEpisodes(clipId: String, videoId: String, page: Int = 1, size: Int = 50) async -> [MGTVEpisode] {
        do {
            let c = Self.jsEscape(clipId)
            let v = Self.jsEscape(videoId)
            let data = try await bridge.callBridgeJSON("window.__MGTVBridge.fetchEpisodes(\(c), \(v), \(page), \(size))")
            return MGTVResponseParser.parseEpisodes(from: data, clipId: clipId)
        } catch {
            return []
        }
    }

    public func fetchComments(videoId: String, page: Int = 1) async -> [MGTVComment] {
        do {
            let v = Self.jsEscape(videoId)
            let data = try await bridge.callBridgeJSON("window.__MGTVBridge.fetchComments(\(v), \(page))")
            struct Wrapper: Decodable { let items: [MGTVComment] }
            return (try? JSONDecoder().decode(Wrapper.self, from: data).items) ?? []
        } catch {
            return []
        }
    }

    public func resolvePlayback(clipId: String, videoId: String, title: String) async -> MGTVResolvedPlayback {
        let cookieHeader = await bridge.exportCookieHeader()
        var headers = MGTVResponseParser.defaultPlaybackHeaders()
        if !cookieHeader.isEmpty {
            headers["Cookie"] = cookieHeader
        }

        if let observed = bridge.lastObservedStreamPayloads[videoId] {
            let parsed = MGTVResponseParser.parsePlayback(from: observed, clipId: clipId, videoId: videoId, fallbackTitle: title)
            return MGTVResolvedPlayback(
                clipId: parsed.clipId,
                videoId: parsed.videoId,
                title: parsed.title,
                streams: parsed.streams,
                headers: headers,
                webPageURL: parsed.webPageURL,
                requiresWebKitFallback: parsed.requiresWebKitFallback
            )
        }

        do {
            let c = Self.jsEscape(clipId)
            let v = Self.jsEscape(videoId)
            let data = try await bridge.callBridgeJSON("window.__MGTVBridge.resolvePlayback(\(c), \(v))")
            let parsed = MGTVResponseParser.parsePlayback(from: data, clipId: clipId, videoId: videoId, fallbackTitle: title)
            return MGTVResolvedPlayback(
                clipId: parsed.clipId,
                videoId: parsed.videoId,
                title: parsed.title,
                streams: parsed.streams,
                headers: headers,
                webPageURL: parsed.webPageURL,
                requiresWebKitFallback: parsed.requiresWebKitFallback
            )
        } catch {
            return MGTVResolvedPlayback(
                clipId: clipId,
                videoId: videoId,
                title: title,
                streams: [],
                headers: headers,
                webPageURL: "https://www.mgtv.com/b/\(clipId)/\(videoId).html",
                requiresWebKitFallback: true
            )
        }
    }

    public func saveWatchProgress(_ record: MGTVWatchRecord) {
        watchHistory.removeAll { $0.id == record.id }
        watchHistory.insert(record, at: 0)
        if watchHistory.count > 60 {
            watchHistory = Array(watchHistory.prefix(60))
        }
        persistLocalState()
    }

    public func toggleFavorite(_ show: MGTVShow) {
        if let idx = favorites.firstIndex(where: { $0.clipId == show.clipId && !show.clipId.isEmpty }) {
            favorites.remove(at: idx)
        } else {
            favorites.insert(show, at: 0)
        }
        persistLocalState()
    }

    public func isFavorite(_ show: MGTVShow) -> Bool {
        favorites.contains { $0.clipId == show.clipId && !show.clipId.isEmpty }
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
        if let d = ud.data(forKey: favoritesKey), let items = try? JSONDecoder().decode([MGTVShow].self, from: d) {
            favorites = items
        }
        searchHistory = ud.stringArray(forKey: searchKey) ?? []
    }

    private func persistLocalState() {
        let ud = UserDefaults.standard
        if let d = try? JSONEncoder().encode(watchHistory) { ud.set(d, forKey: historyKey) }
        if let d = try? JSONEncoder().encode(favorites) { ud.set(d, forKey: favoritesKey) }
        ud.set(searchHistory, forKey: searchKey)
    }

    private static func jsEscape(_ raw: String) -> String {
        if let data = try? JSONEncoder().encode(raw), let str = String(data: data, encoding: .utf8) {
            return str
        }
        return "\"\""
    }

    /// Graceful starter entries shown only while offline / before the web bridge completes first sync.
    public static func fallbackFeaturedShows(channelId: String) -> [MGTVShow] {
        [
            MGTVShow(
                clipId: "338492",
                videoId: "17884122",
                title: "大侦探",
                subtitle: "高能推理真人秀 · 展开 iPhone Duo 沉浸追综",
                coverURL: "",
                badgeText: "独播",
                score: "9.4",
                updateInfo: "每周更新",
                channelId: channelId
            ),
            MGTVShow(
                clipId: "596845",
                videoId: "20451231",
                title: "乘风",
                subtitle: "全开麦舞台竞演 · 半折悬停看舞台发弹幕",
                coverURL: "",
                badgeText: "热播",
                score: "9.1",
                updateInfo: "更新至最新期",
                channelId: channelId
            ),
            MGTVShow(
                clipId: "612311",
                videoId: "21004511",
                title: "歌手",
                subtitle: "直播级音乐现场 · 支持后台音频与画中画",
                coverURL: "",
                badgeText: "臻彩",
                score: "9.3",
                updateInfo: "全集",
                channelId: channelId
            ),
            MGTVShow(
                clipId: "588120",
                videoId: "19822310",
                title: "你好，星期六",
                subtitle: "周末解压必备 · 展开横屏边看边刷评论",
                coverURL: "",
                badgeText: "综艺",
                score: "8.9",
                updateInfo: "每周六更新",
                channelId: channelId
            )
        ]
    }
}
