import Foundation

/// Supported streaming platforms in YingDuo (映多).
/// Defaults to `.mgtv` when decoding legacy persisted records so existing users lose zero data.
public enum MediaPlatform: String, CaseIterable, Identifiable, Codable, Sendable {
    case mgtv = "mgtv"
    case tencent = "tencent"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .mgtv: return "芒果TV"
        case .tencent: return "腾讯视频"
        }
    }

    public var shortBadge: String {
        switch self {
        case .mgtv: return "芒果"
        case .tencent: return "腾讯"
        }
    }

    public var iconSystemName: String {
        switch self {
        case .mgtv: return "flame.circle.fill"
        case .tencent: return "play.diamond.fill"
        }
    }
}

public enum MGTVFeedSort: String, CaseIterable, Identifiable, Codable, Sendable {
    case hot = "c2"
    case latest = "c1"
    case topRated = "c4"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .hot: return "最热"
        case .latest: return "最新更新"
        case .topRated: return "高分好评"
        }
    }

    public var iconSystemName: String {
        switch self {
        case .hot: return "flame.fill"
        case .latest: return "clock.badge.checkmark"
        case .topRated: return "star.fill"
        }
    }
}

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

    public static let tencentDefaults: [MGTVChannel] = [
        MGTVChannel(id: "100113", title: "电视剧", iconSystemName: "tv", webSlug: "tv"),
        MGTVChannel(id: "100109", title: "综艺", iconSystemName: "music.mic", webSlug: "variety"),
        MGTVChannel(id: "100173", title: "电影", iconSystemName: "film", webSlug: "movie"),
        MGTVChannel(id: "100119", title: "动漫", iconSystemName: "wand.and.stars", webSlug: "cartoon"),
        MGTVChannel(id: "100105", title: "纪录片", iconSystemName: "globe.asia.australia", webSlug: "doco")
    ]

    public static func channels(for platform: MediaPlatform) -> [MGTVChannel] {
        switch platform {
        case .mgtv: return defaults
        case .tencent: return tencentDefaults
        }
    }
}

public struct MGTVSubGenre: Identifiable, Hashable, Codable, Sendable {
    public var id: String { tagId }
    public let tagId: String
    public let tagName: String

    public static let all = MGTVSubGenre(tagId: "a1", tagName: "全部")

    public init(tagId: String, tagName: String) {
        self.tagId = tagId
        self.tagName = tagName
    }
}

public struct MGTVShow: Identifiable, Hashable, Codable, Sendable {
    public var id: String { "\(platform.rawValue)-\(clipId)-\(videoId)" }
    public let clipId: String
    public let videoId: String
    public let title: String
    public let subtitle: String
    public let coverURL: String
    public let bannerURL: String
    public let badgeText: String
    public let score: String
    public let updateInfo: String
    public let channelId: String
    public let story: String
    public let year: String
    public let kinds: [String]
    public let platform: MediaPlatform

    public init(
        clipId: String,
        videoId: String,
        title: String,
        subtitle: String,
        coverURL: String,
        bannerURL: String = "",
        badgeText: String,
        score: String,
        updateInfo: String,
        channelId: String,
        story: String = "",
        year: String = "",
        kinds: [String] = [],
        platform: MediaPlatform = .mgtv
    ) {
        self.clipId = clipId
        self.videoId = videoId
        self.title = title
        self.subtitle = subtitle
        self.coverURL = coverURL
        self.bannerURL = bannerURL.isEmpty ? coverURL : bannerURL
        self.badgeText = badgeText
        self.score = score
        self.updateInfo = updateInfo
        self.channelId = channelId
        self.story = story
        self.year = year
        self.kinds = kinds
        self.platform = platform
    }

    private enum CodingKeys: String, CodingKey {
        case clipId, videoId, title, subtitle, coverURL, bannerURL, badgeText, score, updateInfo, channelId, story, year, kinds, platform
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.clipId = try c.decodeIfPresent(String.self, forKey: .clipId) ?? ""
        self.videoId = try c.decodeIfPresent(String.self, forKey: .videoId) ?? ""
        self.title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        self.subtitle = try c.decodeIfPresent(String.self, forKey: .subtitle) ?? ""
        let cov = try c.decodeIfPresent(String.self, forKey: .coverURL) ?? ""
        self.coverURL = cov
        let ban = try c.decodeIfPresent(String.self, forKey: .bannerURL) ?? ""
        self.bannerURL = ban.isEmpty ? cov : ban
        self.badgeText = try c.decodeIfPresent(String.self, forKey: .badgeText) ?? ""
        self.score = try c.decodeIfPresent(String.self, forKey: .score) ?? ""
        self.updateInfo = try c.decodeIfPresent(String.self, forKey: .updateInfo) ?? ""
        self.channelId = try c.decodeIfPresent(String.self, forKey: .channelId) ?? "1000"
        self.story = try c.decodeIfPresent(String.self, forKey: .story) ?? ""
        self.year = try c.decodeIfPresent(String.self, forKey: .year) ?? ""
        self.kinds = try c.decodeIfPresent([String].self, forKey: .kinds) ?? []
        self.platform = try c.decodeIfPresent(MediaPlatform.self, forKey: .platform) ?? .mgtv
    }

    public var webURL: URL? {
        switch platform {
        case .mgtv:
            if !clipId.isEmpty && !videoId.isEmpty {
                return URL(string: "https://m.mgtv.com/b/\(clipId)/\(videoId).html")
            }
            if !clipId.isEmpty {
                return URL(string: "https://m.mgtv.com/h/\(clipId).html")
            }
            return URL(string: "https://m.mgtv.com/")
        case .tencent:
            if !clipId.isEmpty && !videoId.isEmpty {
                return URL(string: "https://m.v.qq.com/x/m/play?cid=\(clipId)&vid=\(videoId)")
            }
            if !clipId.isEmpty {
                return URL(string: "https://m.v.qq.com/x/m/play?cid=\(clipId)")
            }
            return URL(string: "https://m.v.qq.com/")
        }
    }
}

public struct MGTVEpisode: Identifiable, Hashable, Codable, Sendable {
    public var id: String { "\(platform.rawValue)-\(videoId)" }
    public let videoId: String
    public let clipId: String
    public let indexLabel: String
    public let title: String
    public let subTitle: String
    public let durationText: String
    public let coverURL: String
    public let isVIP: Bool
    public let isTrailer: Bool
    public let platform: MediaPlatform

    public init(
        videoId: String,
        clipId: String,
        indexLabel: String,
        title: String,
        subTitle: String,
        durationText: String,
        coverURL: String,
        isVIP: Bool,
        isTrailer: Bool,
        platform: MediaPlatform = .mgtv
    ) {
        self.videoId = videoId
        self.clipId = clipId
        self.indexLabel = indexLabel
        self.title = title
        self.subTitle = subTitle
        self.durationText = durationText
        self.coverURL = coverURL
        self.isVIP = isVIP
        self.isTrailer = isTrailer
        self.platform = platform
    }

    public var displayTitle: String {
        if !subTitle.isEmpty { return subTitle }
        if !title.isEmpty { return title }
        return "第\(indexLabel)集"
    }

    public var isBonusOrExtra: Bool {
        let combined = "\(indexLabel) \(title)"
        let keywords = [
            "加更", "抢鲜", "抢先", "纯享", "先导", "超前企划", "超前",
            "彩蛋", "花絮", "会员版", "真心话", "特辑", "番外", "衍生",
            "陪看", "幕后", "未播", "直拍", "看点", "Reaction", "reaction"
        ]
        for keyword in keywords {
            if combined.contains(keyword) { return true }
        }
        return false
    }

    public var isMainFeature: Bool {
        !isTrailer && !isBonusOrExtra
    }

    public var webURL: URL? {
        switch platform {
        case .mgtv:
            return URL(string: "https://m.mgtv.com/b/\(clipId)/\(videoId).html")
        case .tencent:
            if !clipId.isEmpty && !videoId.isEmpty {
                return URL(string: "https://m.v.qq.com/x/m/play?cid=\(clipId)&vid=\(videoId)")
            }
            return URL(string: "https://m.v.qq.com/x/m/play?cid=\(clipId)")
        }
    }
}

public struct MGTVEpisodePage: Equatable, Sendable {
    public let episodes: [MGTVEpisode]
    public let hasMore: Bool
    public let totalPages: Int

    public init(episodes: [MGTVEpisode], hasMore: Bool, totalPages: Int = 1) {
        self.episodes = episodes
        self.hasMore = hasMore
        self.totalPages = totalPages
    }
}

public struct MGTVStreamOption: Identifiable, Hashable, Codable, Sendable {
    public var id: String { "\(definitionCode)-\(qualityName)-\(url)" }
    public let qualityName: String
    public let definitionCode: String
    public let url: String
    public let isDRM: Bool
    public let isVIPLocked: Bool

    public init(
        qualityName: String,
        definitionCode: String,
        url: String,
        isDRM: Bool,
        isVIPLocked: Bool = false
    ) {
        self.qualityName = qualityName
        self.definitionCode = definitionCode
        self.url = url
        self.isDRM = isDRM
        self.isVIPLocked = isVIPLocked
    }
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
        streams.first(where: { !$0.isDRM && !$0.isVIPLocked && !$0.url.isEmpty })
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
    public var id: String { "\(platform.rawValue)-\(clipId.isEmpty ? videoId : clipId)" }
    public let clipId: String
    public let videoId: String
    public let title: String
    public let episodeTitle: String
    public let coverURL: String
    public let positionSeconds: Double
    public let durationSeconds: Double
    public let updatedAt: Date
    public let platform: MediaPlatform

    public init(
        clipId: String,
        videoId: String,
        title: String,
        episodeTitle: String,
        coverURL: String,
        positionSeconds: Double,
        durationSeconds: Double,
        updatedAt: Date,
        platform: MediaPlatform = .mgtv
    ) {
        self.clipId = clipId
        self.videoId = videoId
        self.title = title
        self.episodeTitle = episodeTitle
        self.coverURL = coverURL
        self.positionSeconds = positionSeconds
        self.durationSeconds = durationSeconds
        self.updatedAt = updatedAt
        self.platform = platform
    }

    private enum CodingKeys: String, CodingKey {
        case clipId, videoId, title, episodeTitle, coverURL, positionSeconds, durationSeconds, updatedAt, platform
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.clipId = try c.decodeIfPresent(String.self, forKey: .clipId) ?? ""
        self.videoId = try c.decodeIfPresent(String.self, forKey: .videoId) ?? ""
        self.title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        self.episodeTitle = try c.decodeIfPresent(String.self, forKey: .episodeTitle) ?? ""
        self.coverURL = try c.decodeIfPresent(String.self, forKey: .coverURL) ?? ""
        self.positionSeconds = try c.decodeIfPresent(Double.self, forKey: .positionSeconds) ?? 0
        self.durationSeconds = try c.decodeIfPresent(Double.self, forKey: .durationSeconds) ?? 0
        self.updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
        self.platform = try c.decodeIfPresent(MediaPlatform.self, forKey: .platform) ?? .mgtv
    }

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
            bannerURL: coverURL,
            badgeText: "续播",
            score: "",
            updateInfo: episodeTitle,
            channelId: platform == .tencent ? "100113" : "1000",
            platform: platform
        )
    }
}

/// Pure JSON decoders/normalizers & Mango TV token generator (unit-tested in MangoDuoTests).
public enum MGTVResponseParser {
    /// Generates Mango TV's `tk2` request token matching `pcweb.api.mgtv.com/player/video`.
    public static func encodeTK2(did: String, timestamp: Int) -> String {
        let raw = "did=\(did)|pno=1030|ver=0.3.0301|clit=\(timestamp)"
        let b64 = Data(raw.utf8).base64EncodedString()
        let urlSafe = b64
            .replacingOccurrences(of: "+", with: "_")
            .replacingOccurrences(of: "/", with: "~")
            .replacingOccurrences(of: "=", with: "-")
        return String(urlSafe.reversed())
    }

    public static func parseShows(from jsonData: Data, fallbackChannelId: String = "1000") -> [MGTVShow] {
        guard let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            return []
        }
        let rawList: [[String: Any]]
        if let items = root["items"] as? [[String: Any]] {
            rawList = items
        } else if let data = root["data"] as? [String: Any],
                  let hitDocs = data["hitDocs"] as? [[String: Any]] {
            rawList = hitDocs
        } else if let data = root["data"] as? [String: Any],
                  let list = data["list"] as? [[String: Any]] {
            rawList = list
        } else {
            rawList = []
        }

        return rawList.compactMap { dict in
            let title = stringValue(dict["title"] ?? dict["name"] ?? dict["clipName"]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return nil }
            let clipId = stringValue(dict["clipId"] ?? dict["clip_id"] ?? dict["cid"] ?? dict["id"])
            let videoId = stringValue(dict["videoId"] ?? dict["video_id"] ?? dict["vid"] ?? dict["playPartId"] ?? dict["partId"])
            guard !clipId.isEmpty || !videoId.isEmpty else { return nil }

            let verticalImg = stringValue(dict["imgV"])
            let defaultImg = stringValue(dict["img"] ?? dict["coverURL"] ?? dict["pic"])
            let horizImg = stringValue(dict["imgUrlH"])
            let cover = normalizeImageURL(verticalImg.isEmpty ? defaultImg : verticalImg)
            let banner = normalizeImageURL(horizImg.isEmpty ? cover : horizImg)

            let badge = extractCornerText(dict["rightCorner"] ?? dict["badgeText"] ?? dict["cornerTitle"])
            let subtitle = stringValue(dict["subtitle"] ?? dict["subTitle"] ?? dict["story"] ?? dict["desc"])
            let story = stringValue(dict["story"] ?? dict["desc"] ?? dict["intro"])
            let year = stringValue(dict["year"])
            let kinds: [String] = (dict["kind"] as? [Any])?.compactMap { item in
                let s = stringValue(item).trimmingCharacters(in: .whitespacesAndNewlines)
                return s.isEmpty ? nil : s
            } ?? []

            return MGTVShow(
                clipId: clipId,
                videoId: videoId,
                title: title,
                subtitle: subtitle,
                coverURL: cover,
                bannerURL: banner,
                badgeText: badge,
                score: stringValue(dict["score"]),
                updateInfo: stringValue(dict["updateInfo"] ?? dict["update_info"] ?? dict["time"]),
                channelId: stringValue(dict["channelId"]).isEmpty ? fallbackChannelId : stringValue(dict["channelId"]),
                story: story,
                year: year,
                kinds: kinds
            )
        }
    }

    /// Parses `https://pianku.api.mgtv.com/rider/config/channel/v1?channelId=...` into live channel sub-genres (`kind`).
    public static func parseChannelSubGenres(from jsonData: Data) -> [MGTVSubGenre] {
        guard let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let data = root["data"] as? [String: Any],
              let listItems = data["listItems"] as? [[String: Any]] else {
            return [.all]
        }

        guard let kindSection = listItems.first(where: { stringValue($0["eName"]) == "kind" }),
              let rawItems = kindSection["items"] as? [[String: Any]] else {
            return [.all]
        }

        var result: [MGTVSubGenre] = []
        var seen: Set<String> = []
        for item in rawItems {
            let tagId = stringValue(item["tagId"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let tagName = stringValue(item["tagName"]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !tagId.isEmpty, !tagName.isEmpty, seen.insert(tagId).inserted else { continue }
            result.append(MGTVSubGenre(tagId: tagId, tagName: tagName))
        }

        if result.isEmpty {
            return [.all]
        }
        if !result.contains(where: { $0.tagId == "a1" }) {
            result.insert(.all, at: 0)
        }
        return result
    }

    /// Parses `https://mobileso.bz.mgtv.com/pc/suggest/v1?q=...` into playable MGTVShow items.
    public static func parseSuggestSearch(from jsonData: Data) -> [MGTVShow] {
        guard let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let data = root["data"] as? [String: Any],
              let suggest = data["suggest"] as? [[String: Any]] else {
            return []
        }

        var results: [MGTVShow] = []
        var seenIds: Set<String> = []

        for item in suggest {
            let rawTitle = stringValue(item["title"] ?? item["showTitle"])
                .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawTitle.isEmpty else { continue }

            let urlStr = stringValue(item["url"])
            var clipId = stringValue(item["cid"])
            if clipId == "0" { clipId = "" }
            var videoId = ""

            if let match = extractMangoIDs(from: urlStr) {
                if clipId.isEmpty { clipId = match.clipId }
                if videoId.isEmpty { videoId = match.videoId }
            }

            if let videoList = item["videoList"] as? [[String: Any]],
               let firstEp = videoList.first,
               let epURL = firstEp["url"] as? String,
               let epMatch = extractMangoIDs(from: epURL) {
                if clipId.isEmpty { clipId = epMatch.clipId }
                if videoId.isEmpty { videoId = epMatch.videoId }
            }

            guard !clipId.isEmpty || !videoId.isEmpty else { continue }
            let dedupKey = clipId.isEmpty ? videoId : clipId
            guard !seenIds.contains(dedupKey) else { continue }
            seenIds.insert(dedupKey)

            let cover = normalizeImageURL(stringValue(item["img"] ?? item["cover"]))
            let subtitle = stringValue(item["subtitle"] ?? item["desc"] ?? item["typeName"])
            let year = stringValue(item["year"])
            let badge = stringValue(item["clipTag"]).isEmpty ? stringValue(item["typeName"]) : stringValue(item["clipTag"])

            results.append(MGTVShow(
                clipId: clipId,
                videoId: videoId,
                title: rawTitle,
                subtitle: subtitle,
                coverURL: cover,
                bannerURL: cover,
                badgeText: badge,
                score: "",
                updateInfo: year,
                channelId: "1000"
            ))
        }
        return results
    }

    public static func parseEpisodesPage(from jsonData: Data, clipId fallbackClipId: String) -> MGTVEpisodePage {
        guard let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            return MGTVEpisodePage(episodes: [], hasMore: false)
        }
        let dataDict = (root["data"] as? [String: Any]) ?? root
        let list = (dataDict["list"] as? [[String: Any]]) ?? (dataDict["items"] as? [[String: Any]]) ?? []
        let currentPage = Int(doubleValue(dataDict["current_page"]))
        let totalPage = Int(doubleValue(dataDict["total_page"]))
        let hasMore = (totalPage > 0 && currentPage > 0) ? (currentPage < totalPage) : (list.count >= 30)

        let episodes: [MGTVEpisode] = list.enumerated().compactMap { idx, dict in
            let videoId = stringValue(dict["video_id"] ?? dict["videoId"] ?? dict["vid"])
            guard !videoId.isEmpty else { return nil }
            let clipId = stringValue(dict["clip_id"] ?? dict["clipId"]).isEmpty
                ? fallbackClipId
                : stringValue(dict["clip_id"] ?? dict["clipId"])
            let t1 = stringValue(dict["t1"] ?? dict["title"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let t2 = stringValue(dict["t2"] ?? dict["t3"] ?? dict["subTitle"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let t3 = stringValue(dict["t3"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let t4 = stringValue(dict["t4"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let duration = stringValue(dict["time"] ?? dict["durationText"])
            let cover = normalizeImageURL(stringValue(dict["img"] ?? dict["coverURL"]))
            let isVIP = boolValue(dict["isvip"] ?? dict["isVIP"])
            let intact = stringValue(dict["isIntact"])
            let isTrailer = intact == "2" || intact == "3" || t1.contains("预告") || t2.contains("预告") || t1.contains("花絮") || t3.contains("看点")

            // Note: `variety/showlist` puts full title in `t1` and date (YYYY-MM-DD) in `t2`.
            let isShowlistShape = firstRegexMatch(#"^\d{4}-\d{2}-\d{2}"#, in: t2) != nil && t4.isEmpty
            let effectiveT1 = isShowlistShape ? "" : t1
            let effectiveT2 = isShowlistShape ? t1 : t2
            let effectiveT4 = isShowlistShape ? t2 : t4

            let indexLabel = resolveEpisodeLabel(
                t1: effectiveT1,
                t2: effectiveT2,
                t3: t3,
                t4: effectiveT4,
                intact: intact,
                fallbackIndex: idx + 1
            )
            let cleanSub = stripLeadingLabelPrefix(effectiveT2)
            let title = effectiveT2.isEmpty ? indexLabel : effectiveT2

            return MGTVEpisode(
                videoId: videoId,
                clipId: clipId,
                indexLabel: indexLabel,
                title: title,
                subTitle: cleanSub,
                durationText: duration,
                coverURL: cover,
                isVIP: isVIP,
                isTrailer: isTrailer
            )
        }
        return MGTVEpisodePage(episodes: episodes, hasMore: hasMore, totalPages: max(totalPage, 1))
    }

    public static func parseEpisodes(from jsonData: Data, clipId fallbackClipId: String) -> [MGTVEpisode] {
        parseEpisodesPage(from: jsonData, clipId: fallbackClipId).episodes
    }

    public static func parseComments(from jsonData: Data) -> [MGTVComment] {
        guard let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            return []
        }
        let data = (root["data"] as? [String: Any]) ?? root
        let list = (data["list"] as? [[String: Any]]) ?? (data["items"] as? [[String: Any]]) ?? []

        return list.compactMap { dict in
            let content = stringValue(dict["content"]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !content.isEmpty else { return nil }
            let user = (dict["user"] as? [String: Any]) ?? [:]
            let author = stringValue(user["nickName"] ?? dict["authorName"]).isEmpty
                ? "芒果观众"
                : stringValue(user["nickName"] ?? dict["authorName"])
            let avatar = normalizeImageURL(stringValue(user["headImg"] ?? dict["avatarURL"]))
            let id = stringValue(dict["commentId"] ?? dict["id"]).isEmpty ? UUID().uuidString : stringValue(dict["commentId"] ?? dict["id"])
            let likes = Int(doubleValue(dict["upCount"] ?? dict["likeCount"]))
            let dateText = stringValue(dict["date"] ?? dict["createTimeText"])

            return MGTVComment(
                id: id,
                authorName: author,
                avatarURL: avatar,
                content: content,
                likeCount: likes,
                createTimeText: dateText
            )
        }
    }

    public static func parsePlayback(
        from jsonData: Data,
        clipId: String,
        videoId: String,
        fallbackTitle: String
    ) -> MGTVResolvedPlayback {
        let webPage = "https://m.mgtv.com/b/\(clipId)/\(videoId).html"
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
            let name = stringValue(item["name"] ?? item["qualityName"]).isEmpty
                ? "自动"
                : stringValue(item["name"] ?? item["qualityName"])
            let defCode = stringValue(item["def"] ?? item["definitionCode"])
            let rawURL = stringValue(item["url"])

            if rawURL.isEmpty {
                // Empty url indicates VIP-locked quality when user is not logged in as VIP.
                options.append(MGTVStreamOption(
                    qualityName: name,
                    definitionCode: defCode,
                    url: "",
                    isDRM: false,
                    isVIPLocked: true
                ))
                continue
            }

            let fullURL: String
            if rawURL.hasPrefix("http://") || rawURL.hasPrefix("https://") {
                fullURL = rawURL
            } else if !primaryDomain.isEmpty {
                fullURL = primaryDomain + rawURL
            } else {
                continue
            }

            let isDRM = boolValue(item["isDRM"] ?? item["drm"]) || fullURL.lowercased().contains("drm")
            options.append(MGTVStreamOption(
                qualityName: name,
                definitionCode: defCode,
                url: fullURL,
                isDRM: isDRM,
                isVIPLocked: false
            ))
        }

        options.sort { lhs, rhs in
            qualityRank(lhs.qualityName) > qualityRank(rhs.qualityName)
        }

        let headers = (data["headers"] as? [String: String]) ?? defaultPlaybackHeaders()
        let explicitFallback = boolValue(data["requiresWebKitFallback"])
        let hasUsableNative = options.contains(where: { !$0.isDRM && !$0.isVIPLocked && !$0.url.isEmpty })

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
            // Mango TV rdbarrage `time` is ALWAYS in milliseconds (e.g. 560 -> 0.56s).
            let rawTimeMs = doubleValue(dict["time"])
            let seconds = max(0, rawTimeMs / 1000.0)
            let id = stringValue(dict["ids"] ?? dict["id"]).isEmpty ? UUID().uuidString : stringValue(dict["ids"] ?? dict["id"])
            let color = stringValue(dict["v2_color"] ?? dict["color"]).isEmpty ? "#FFFFFF" : stringValue(dict["v2_color"] ?? dict["color"])
            let isVIP = boolValue(dict["v2_up_count"]) || stringValue(dict["type"]) == "vip"
            return MGTVDanmakuItem(id: id, timeSeconds: seconds, content: content, colorHex: color, isVIP: isVIP)
        }
    }

    public static func extractMangoIDs(from urlString: String) -> (clipId: String, videoId: String)? {
        guard let regex = try? NSRegularExpression(pattern: #"/(?:b|h)/(\d+)(?:/(\d+))?\.html"#),
              let match = regex.firstMatch(in: urlString, range: NSRange(urlString.startIndex..., in: urlString)) else {
            return nil
        }
        let clipRange = Range(match.range(at: 1), in: urlString)
        let vidRange = match.range(at: 2).location != NSNotFound ? Range(match.range(at: 2), in: urlString) : nil
        let clipId = clipRange.map { String(urlString[$0]) } ?? ""
        let videoId = vidRange.map { String(urlString[$0]) } ?? ""
        guard !clipId.isEmpty else { return nil }
        return (clipId, videoId)
    }

    /// Extracts `(cid, vid)` from Tencent Video URLs (`v.qq.com/x/cover/<cid>/<vid>.html` or `m.v.qq.com/x/m/play?cid=...&vid=...`).
    public static func extractTencentIDs(from urlString: String) -> (clipId: String, videoId: String)? {
        guard urlString.lowercased().contains("qq.com") else { return nil }
        if let regex = try? NSRegularExpression(pattern: #"/x/cover/([a-zA-Z0-9]+)(?:/([a-zA-Z0-9]+))?\.html"#),
           let match = regex.firstMatch(in: urlString, range: NSRange(urlString.startIndex..., in: urlString)),
           let cidRange = Range(match.range(at: 1), in: urlString) {
            let cid = String(urlString[cidRange])
            let vid = match.range(at: 2).location != NSNotFound
                ? Range(match.range(at: 2), in: urlString).map { String(urlString[$0]) } ?? ""
                : ""
            if !cid.isEmpty { return (cid, vid) }
        }
        if let comps = URLComponents(string: urlString), let items = comps.queryItems {
            let cid = items.first(where: { $0.name == "cid" })?.value ?? ""
            let vid = items.first(where: { $0.name == "vid" })?.value ?? ""
            if !cid.isEmpty || !vid.isEmpty { return (cid, vid) }
        }
        return nil
    }

    public static func defaultPlaybackHeaders() -> [String: String] {
        [
            "Referer": "https://www.mgtv.com/",
            "Origin": "https://www.mgtv.com",
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        ]
    }

    /// Produces accurate human-readable labels ("第10期上", "第10期下", "真心话第1期", "加更第8期", "第2集", "下期预告")
    /// and NEVER converts spin-off colon titles ("真心话：...") or raw list indexes into bogus "第33期" / "第3期".
    public static func resolveEpisodeLabel(
        t1: String,
        t2: String,
        t3: String,
        t4: String,
        intact: String,
        fallbackIndex: Int
    ) -> String {
        // 1. TV dramas & anime explicitly provide "第1集", "第2集" in `t4`.
        if t4.hasPrefix("第") && (t4.contains("集") || t4.contains("期")) {
            if intact == "3" || t3.contains("看点") {
                return "\(t4)·看点"
            }
            return t4
        }

        // 2. Explicit "第X期上/下" or "第X集" directly in t2 (highest accuracy for Mango & Tencent variety!).
        if let matched = firstRegexMatch(#"第\d+[期集](?:[上中下])?"#, in: t2) {
            if t2.contains("纯享") { return "\(matched)·纯享" }
            if t2.contains("加更") { return "加更\(matched)" }
            if t2.contains("抢鲜") || t2.contains("抢先") { return "抢鲜\(matched)" }
            return matched
        }

        // 3. Special variety editions & spin-offs (真心话 / 加更版 / 抢鲜版 / 先导片 / 纯享版 / 超前企划 / 特辑 / 番外 / 陪看 / 预告).
        let specialKeywords = [
            "抢鲜版", "抢先看", "加更版", "加更", "真心话", "先导片上", "先导片下", "先导片", "先导",
            "纯享版", "纯享", "超前企划", "超前", "会员版", "彩蛋", "特辑", "番外", "衍生",
            "陪看", "幕后", "未播", "直拍", "下期预告", "预告"
        ]
        for special in specialKeywords {
            if t2.contains(special) || t1.contains(special) {
                let shortTag = special.replacingOccurrences(of: "版", with: "")
                if let matched = firstRegexMatch(#"第\d+[期集](?:[上中下])?"#, in: t3) {
                    return "\(shortTag)\(matched)"
                }
                return shortTag
            }
        }

        // 4. Short preview/highlight clips (intact == "2" or "3") should NEVER become fake "第30期"!
        if intact == "2" || intact == "3" {
            if let matched = firstRegexMatch(#"第\d+[期集](?:[上中下])?"#, in: t3) {
                return "\(matched)·预告"
            }
            return "下期预告"
        }

        // 5. Colon-prefixed spin-off titles in t2 (e.g. "卧底日记：..." with t3 "...卧底日记第1期") should keep their prefix!
        let colonPrefix = leadingLabelPrefix(t2)
        if let matched = firstRegexMatch(#"第\d+[期集](?:[上中下])?"#, in: t3) {
            if let prefix = colonPrefix, !prefix.contains("第") {
                return "\(prefix)\(matched)"
            }
            return matched
        }
        if let prefix = colonPrefix, !prefix.isEmpty {
            return prefix
        }

        // 6. If t1 already contains Chinese unit (集/期/话/番外/正片), keep it directly.
        if !t1.isEmpty && (t1.contains("集") || t1.contains("期") || t1.contains("话") || t1.contains("正片") || t1.contains("预告")) {
            return t1
        }

        // 7. Numeric t1 fallback: use YYYY-MM-DD in t4 to distinguish variety ("MM-DD期" / "第X期") vs drama ("第X集").
        let isDateFormat = firstRegexMatch(#"^\d{4}-\d{2}-\d{2}"#, in: t4) != nil
        if isDateFormat {
            // If t1 is missing (e.g. variety/showlist) or suspiciously inflated vs air date, prefer MM-DD期.
            if t1.isEmpty, let mmdd = firstRegexMatch(#"\d{2}-\d{2}$"#, in: String(t4.prefix(10))) {
                return "\(mmdd)期"
            }
            let num = t1.isEmpty ? "\(fallbackIndex)" : t1
            return "第\(num)期"
        }
        let num = t1.isEmpty ? "\(fallbackIndex)" : t1
        return "第\(num)集"
    }

    private static func leadingLabelPrefix(_ raw: String) -> String? {
        guard let colonRange = raw.range(of: "：") ?? raw.range(of: ":") else { return nil }
        let before = String(raw[..<colonRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard before.count >= 2 && before.count <= 6 else { return nil }
        return before
    }

    private static func stripLeadingLabelPrefix(_ raw: String) -> String {
        guard !raw.isEmpty else { return "" }
        if let colonRange = raw.range(of: "：") ?? raw.range(of: ":") {
            let after = String(raw[colonRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !after.isEmpty { return after }
        }
        return raw
    }

    private static func firstRegexMatch(_ pattern: String, in text: String) -> String? {
        guard !text.isEmpty,
              let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range, in: text) else {
            return nil
        }
        return String(text[range])
    }

    private static func extractCornerText(_ any: Any?) -> String {
        if let dict = any as? [String: Any] {
            return stringValue(dict["text"] ?? dict["title"])
        }
        return stringValue(any)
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
