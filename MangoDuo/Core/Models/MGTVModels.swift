import Foundation

public struct MGTVChannel: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let title: String
    public let iconSystemName: String
    public let webSlug: String

    public static let defaults: [MGTVChannel] = [
        MGTVChannel(id: "1000", title: "精选", iconSystemName: "sparkles.tv", webSlug: ""),
        MGTVChannel(id: "1", title: "综艺", iconSystemName: "music.mic", webSlug: "zongyi"),
        MGTVChannel(id: "2", title: "电视剧", iconSystemName: "tv", webSlug: "dianshiju"),
        MGTVChannel(id: "3", title: "电影", iconSystemName: "film", webSlug: "dianying"),
        MGTVChannel(id: "50", title: "动漫", iconSystemName: "wand.and.stars", webSlug: "dongman"),
        MGTVChannel(id: "51", title: "纪录片", iconSystemName: "globe.asia.australia", webSlug: "jilupian"),
        MGTVChannel(id: "10", title: "少儿", iconSystemName: "face.smiling", webSlug: "shaoer")
    ]
}

public struct MGTVShow: Identifiable, Hashable, Codable, Sendable {
    public var id: String { "\(clipId)-\(videoId)" }
    public let clipId: String
    public let videoId: String
    public let title: String
    public let subtitle: String
    public let coverURL: String
    public let badgeText: String
    public let score: String
    public let updateInfo: String
    public let channelId: String

    public var webURL: URL? {
        if !clipId.isEmpty && !videoId.isEmpty {
            return URL(string: "https://www.mgtv.com/b/\(clipId)/\(videoId).html")
        }
        if !clipId.isEmpty {
            return URL(string: "https://www.mgtv.com/h/\(clipId).html")
        }
        return URL(string: "https://www.mgtv.com/")
    }
}

public struct MGTVEpisode: Identifiable, Hashable, Codable, Sendable {
    public var id: String { videoId }
    public let videoId: String
    public let clipId: String
    public let indexLabel: String
    public let title: String
    public let subTitle: String
    public let durationText: String
    public let coverURL: String
    public let isVIP: Bool
    public let isTrailer: Bool

    public var webURL: URL? {
        URL(string: "https://www.mgtv.com/b/\(clipId)/\(videoId).html")
    }
}

public struct MGTVStreamOption: Identifiable, Hashable, Codable, Sendable {
    public var id: String { "\(definitionCode)-\(url)" }
    public let qualityName: String
    public let definitionCode: String
    public let url: String
    public let isDRM: Bool
}

public struct MGTVResolvedPlayback: Equatable, Codable, Sendable {
    public let clipId: String
    public let videoId: String
    public let title: String
    public let streams: [MGTVStreamOption]
    public let headers: [String: String]
    public let webPageURL: String
    public let requiresWebKitFallback: Bool

    public var preferredNativeStream: MGTVStreamOption? {
        streams.first(where: { !$0.isDRM && !$0.url.isEmpty })
    }
}

public struct MGTVDanmakuItem: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let timeSeconds: Double
    public let content: String
    public let colorHex: String
    public let isVIP: Bool
}

public struct MGTVComment: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let authorName: String
    public let avatarURL: String
    public let content: String
    public let likeCount: Int
    public let createTimeText: String
}

public struct MGTVUserAccount: Equatable, Codable, Sendable {
    public let isLoggedIn: Bool
    public let nickname: String
    public let avatarURL: String
    public let isVIP: Bool
    public let vipLabel: String

    public static let guest = MGTVUserAccount(
        isLoggedIn: false,
        nickname: "未登录",
        avatarURL: "",
        isVIP: false,
        vipLabel: "登录芒果TV账号同步会员与追剧记录"
    )
}

public struct MGTVWatchRecord: Identifiable, Hashable, Codable, Sendable {
    public var id: String { clipId.isEmpty ? videoId : clipId }
    public let clipId: String
    public let videoId: String
    public let title: String
    public let episodeTitle: String
    public let coverURL: String
    public let positionSeconds: Double
    public let durationSeconds: Double
    public let updatedAt: Date

    public var progressFraction: Double {
        guard durationSeconds > 1 else { return 0 }
        return min(max(positionSeconds / durationSeconds, 0), 1)
    }

    public func asShow() -> MGTVShow {
        MGTVShow(
            clipId: clipId,
            videoId: videoId,
            title: title,
            subtitle: episodeTitle,
            coverURL: coverURL,
            badgeText: "续播",
            score: "",
            updateInfo: episodeTitle,
            channelId: "1000"
        )
    }
}

/// Pure JSON decoders/normalizers for Mango TV API & bridge payloads (unit-tested in MangoDuoTests).
public enum MGTVResponseParser {
    public static func parseShows(from jsonData: Data, fallbackChannelId: String = "1000") -> [MGTVShow] {
        guard let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            return []
        }
        let rawList: [[String: Any]]
        if let items = root["items"] as? [[String: Any]] {
            rawList = items
        } else if let data = root["data"] as? [String: Any],
                  let list = data["list"] as? [[String: Any]] {
            rawList = list
        } else if let data = root["data"] as? [String: Any],
                  let hitDocs = data["hitDocs"] as? [[String: Any]] {
            rawList = hitDocs
        } else {
            rawList = []
        }

        return rawList.compactMap { dict in
            let title = stringValue(dict["title"] ?? dict["name"] ?? dict["clipName"]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return nil }
            let clipId = stringValue(dict["clipId"] ?? dict["clip_id"] ?? dict["cid"] ?? dict["id"])
            let videoId = stringValue(dict["videoId"] ?? dict["video_id"] ?? dict["vid"] ?? dict["playPartId"])
            guard !clipId.isEmpty || !videoId.isEmpty else { return nil }

            let cover = normalizeImageURL(stringValue(dict["coverURL"] ?? dict["img"] ?? dict["pic"] ?? dict["v_img"]))
            return MGTVShow(
                clipId: clipId,
                videoId: videoId,
                title: title,
                subtitle: stringValue(dict["subtitle"] ?? dict["subTitle"] ?? dict["story"] ?? dict["desc"]),
                coverURL: cover,
                badgeText: stringValue(dict["badgeText"] ?? dict["cornerTitle"] ?? dict["rightCorner"]),
                score: stringValue(dict["score"]),
                updateInfo: stringValue(dict["updateInfo"] ?? dict["update_info"] ?? dict["time"]),
                channelId: stringValue(dict["channelId"]).isEmpty ? fallbackChannelId : stringValue(dict["channelId"])
            )
        }
    }

    public static func parseEpisodes(from jsonData: Data, clipId fallbackClipId: String) -> [MGTVEpisode] {
        guard let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            return []
        }
        let dataDict = (root["data"] as? [String: Any]) ?? root
        let list = (dataDict["list"] as? [[String: Any]]) ?? (dataDict["items"] as? [[String: Any]]) ?? []

        return list.enumerated().compactMap { idx, dict in
            let videoId = stringValue(dict["video_id"] ?? dict["videoId"] ?? dict["vid"])
            guard !videoId.isEmpty else { return nil }
            let clipId = stringValue(dict["clip_id"] ?? dict["clipId"]).isEmpty
                ? fallbackClipId
                : stringValue(dict["clip_id"] ?? dict["clipId"])
            let title = stringValue(dict["t1"] ?? dict["title"] ?? dict["t4"] ?? "第\(idx + 1)集")
            let subTitle = stringValue(dict["t2"] ?? dict["t3"] ?? dict["subTitle"])
            let duration = stringValue(dict["time"] ?? dict["durationText"])
            let cover = normalizeImageURL(stringValue(dict["img"] ?? dict["coverURL"]))
            let isVIP = boolValue(dict["isvip"] ?? dict["isVIP"])
            let isTrailer = stringValue(dict["isIntact"]) == "2" || title.contains("预告") || title.contains("花絮")
            let indexLabel = stringValue(dict["t1"]).isEmpty ? "\(idx + 1)" : stringValue(dict["t1"])

            return MGTVEpisode(
                videoId: videoId,
                clipId: clipId,
                indexLabel: indexLabel,
                title: title,
                subTitle: subTitle,
                durationText: duration,
                coverURL: cover,
                isVIP: isVIP,
                isTrailer: isTrailer
            )
        }
    }

    public static func parsePlayback(
        from jsonData: Data,
        clipId: String,
        videoId: String,
        fallbackTitle: String
    ) -> MGTVResolvedPlayback {
        let webPage = "https://www.mgtv.com/b/\(clipId)/\(videoId).html"
        guard let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            return MGTVResolvedPlayback(
                clipId: clipId,
                videoId: videoId,
                title: fallbackTitle,
                streams: [],
                headers: defaultPlaybackHeaders(),
                webPageURL: webPage,
                requiresWebKitFallback: true
            )
        }

        let data = (root["data"] as? [String: Any]) ?? root
        let domains = (data["stream_domain"] as? [String]) ?? (data["domains"] as? [String]) ?? []
        let primaryDomain = domains.first ?? ""
        let rawStreams = (data["stream"] as? [[String: Any]]) ?? (data["streams"] as? [[String: Any]]) ?? []
        let title = stringValue(data["title"]).isEmpty ? fallbackTitle : stringValue(data["title"])

        var options: [MGTVStreamOption] = []
        for item in rawStreams {
            let rawURL = stringValue(item["url"])
            guard !rawURL.isEmpty else { continue }
            let fullURL: String
            if rawURL.hasPrefix("http://") || rawURL.hasPrefix("https://") {
                fullURL = rawURL
            } else if !primaryDomain.isEmpty {
                fullURL = primaryDomain + rawURL
            } else {
                continue
            }

            let name = stringValue(item["name"] ?? item["qualityName"]).isEmpty
                ? "自动"
                : stringValue(item["name"] ?? item["qualityName"])
            let defCode = stringValue(item["def"] ?? item["definitionCode"])
            let isDRM = boolValue(item["isDRM"] ?? item["drm"]) || fullURL.lowercased().contains("drm")
            options.append(MGTVStreamOption(qualityName: name, definitionCode: defCode, url: fullURL, isDRM: isDRM))
        }

        // Prefer higher-definition non-DRM streams first.
        options.sort { lhs, rhs in
            qualityRank(lhs.qualityName) > qualityRank(rhs.qualityName)
        }

        let headers = (data["headers"] as? [String: String]) ?? defaultPlaybackHeaders()
        let explicitFallback = boolValue(data["requiresWebKitFallback"])
        let hasUsableNative = options.contains(where: { !$0.isDRM && !$0.url.isEmpty })

        return MGTVResolvedPlayback(
            clipId: clipId,
            videoId: videoId,
            title: title,
            streams: options,
            headers: headers,
            webPageURL: webPage,
            requiresWebKitFallback: explicitFallback || !hasUsableNative
        )
    }

    public static func parseDanmakuSlice(from jsonData: Data) -> [MGTVDanmakuItem] {
        guard let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            return []
        }
        let data = (root["data"] as? [String: Any]) ?? root
        let items = (data["items"] as? [[String: Any]]) ?? []
        return items.compactMap { dict in
            let content = stringValue(dict["content"]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !content.isEmpty else { return nil }
            let rawTime = doubleValue(dict["time"])
            // Mango TV danmaku timestamps are typically in milliseconds.
            let seconds = rawTime > 10_000 ? rawTime / 1000.0 : rawTime
            let id = stringValue(dict["id"]).isEmpty ? UUID().uuidString : stringValue(dict["id"])
            let color = stringValue(dict["v2_color"] ?? dict["color"]).isEmpty ? "#FFFFFF" : stringValue(dict["v2_color"] ?? dict["color"])
            let isVIP = boolValue(dict["v2_up_count"]) || stringValue(dict["type"]) == "vip"
            return MGTVDanmakuItem(id: id, timeSeconds: max(0, seconds), content: content, colorHex: color, isVIP: isVIP)
        }
    }

    public static func defaultPlaybackHeaders() -> [String: String] {
        [
            "Referer": "https://www.mgtv.com/",
            "Origin": "https://www.mgtv.com",
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"
        ]
    }

    private static func qualityRank(_ name: String) -> Int {
        if name.contains("4K") || name.contains("臻彩") { return 500 }
        if name.contains("蓝光") || name.contains("1080") { return 400 }
        if name.contains("超清") || name.contains("720") { return 300 }
        if name.contains("高清") || name.contains("540") { return 200 }
        return 100
    }

    private static func normalizeImageURL(_ raw: String) -> String {
        if raw.hasPrefix("//") { return "https:" + raw }
        if raw.hasPrefix("http://") { return raw.replacingOccurrences(of: "http://", with: "https://") }
        return raw
    }

    private static func stringValue(_ any: Any?) -> String {
        if let s = any as? String { return s }
        if let n = any as? NSNumber { return n.stringValue }
        return ""
    }

    private static func doubleValue(_ any: Any?) -> Double {
        if let d = any as? Double { return d }
        if let i = any as? Int { return Double(i) }
        if let s = any as? String, let d = Double(s) { return d }
        return 0
    }

    private static func boolValue(_ any: Any?) -> Bool {
        if let b = any as? Bool { return b }
        if let n = any as? NSNumber { return n.intValue != 0 }
        if let s = any as? String { return s == "1" || s.lowercased() == "true" }
        return false
    }
}
