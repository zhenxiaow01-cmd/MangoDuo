import Foundation
import WebKit

/// Native URLSession client for Tencent Video public catalog, sub-genre filters,
/// search, and episode lists (`pbaccess.video.qq.com`), sharing the user's own
/// Tencent Video login session via `WKWebsiteDataStore.default()` (compliant, no DRM/VIP bypass).
@MainActor
public final class TencentVideoAPI {
    public static let shared = TencentVideoAPI()

    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 20
        self.session = URLSession(configuration: config)
    }

    public func currentCookieHeader() async -> String {
        let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        let filtered = cookies.filter { $0.domain.contains("qq.com") }
        return filtered.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
    }

    private func postJSON(urlString: String, body: [String: Any], includeCookies: Bool = true) async throws -> Data {
        guard let url = URL(string: urlString) else { throw URLError(.badURL) }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("https://v.qq.com/", forHTTPHeaderField: "Referer")
        req.setValue("https://v.qq.com", forHTTPHeaderField: "Origin")
        req.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
            forHTTPHeaderField: "User-Agent"
        )
        if includeCookies {
            let cookie = await currentCookieHeader()
            if !cookie.isEmpty {
                req.setValue(cookie, forHTTPHeaderField: "Cookie")
            }
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return data
    }

    private func tencentSortCode(for sort: MGTVFeedSort, channelId: String) -> String {
        switch sort {
        case .hot:
            return "75"
        case .latest:
            switch channelId {
            case "100109", "100119": return "23"
            case "100173": return "83"
            case "100105": return "74"
            default: return "79"
            }
        case .topRated:
            return channelId == "100173" ? "81" : "85"
        }
    }

    /// Fetches Tencent Video channel catalog AND live `类型` (`itype`) sub-genres in one RPC call.
    public func fetchChannelFeed(
        channelId: String,
        sort: MGTVFeedSort = .hot,
        kindId: String = "a1",
        page: Int = 1
    ) async throws -> (shows: [MGTVShow], subGenres: [MGTVSubGenre]) {
        let sortVal = tencentSortCode(for: sort, channelId: channelId)
        var filterParams = "sort=\(sortVal)"
        if !kindId.isEmpty && kindId != "a1" && kindId != "-1" {
            filterParams += "&itype=\(kindId)"
        }

        let payload: [String: Any] = [
            "page_params": [
                "channel_id": channelId,
                "filter_params": filterParams,
                "page_type": "channel_operation",
                "page_id": "channel_list_second_page"
            ],
            "page_context": [
                "page_index": "\(max(0, page - 1))"
            ],
            "has_cache": 1
        ]

        let url = "https://pbaccess.video.qq.com/trpc.universal_backend_service.page_server_rpc.PageServer/GetPageData?video_appid=1000005&vplatform=2&vversion_name=8.2.96"
        let data = try await postJSON(urlString: url, body: payload)
        return TencentResponseParser.parseChannelFeed(from: data, channelId: channelId)
    }

    /// Searches Tencent Video catalog via verified `MultiTerminalSearch/MbSearch`.
    public func search(keyword: String) async throws -> [MGTVShow] {
        let payload: [String: Any] = [
            "version": "25042201",
            "clientType": 1,
            "filterValue": "",
            "uuid": UUID().uuidString.lowercased(),
            "retry": 0,
            "query": keyword,
            "pagenum": 0,
            "isPrefetch": true,
            "pagesize": 15,
            "queryFrom": 0,
            "searchDatakey": "",
            "transInfo": "",
            "isneedQc": true,
            "preQid": "",
            "adClientInfo": "",
            "extraInfo": [
                "isNewMarkLabel": "1",
                "multi_terminal_pc": "1"
            ]
        ]
        let url = "https://pbaccess.video.qq.com/trpc.videosearch.mobile_search.MultiTerminalSearch/MbSearch?vplatform=2"
        let data = try await postJSON(urlString: url, body: payload)
        return TencentResponseParser.parseSearch(from: data)
    }

    /// Fetches full episode list for a Tencent Video `cid` via `vsite_episode_list`.
    public func fetchEpisodesPage(cid: String, page: Int = 1) async throws -> MGTVEpisodePage {
        let payload: [String: Any] = [
            "page_params": [
                "req_from": "web_vsite",
                "page_id": "vsite_episode_list",
                "page_type": "detail_operation",
                "id_type": "1",
                "page_size": "50",
                "cid": cid,
                "vid": "",
                "lid": "",
                "page_num": page > 1 ? "\(page - 1)" : "",
                "page_context": "",
                "detail_page_type": "1"
            ],
            "has_cache": 1
        ]
        let url = "https://pbaccess.video.qq.com/trpc.universal_backend_service.page_server_rpc.PageServer/GetPageData?video_appid=3000010&vplatform=2"
        let data = try await postJSON(urlString: url, body: payload)
        return TencentResponseParser.parseEpisodesPage(from: data, cid: cid)
    }

    /// Resolves playback for a Tencent Video episode via the official mobile WebKit player
    /// (respecting DRM and user's own Tencent Video VIP cookies).
    public func resolvePlayback(cid: String, vid: String, title: String) async -> MGTVResolvedPlayback {
        let webPage: String
        if !cid.isEmpty && !vid.isEmpty {
            webPage = "https://m.v.qq.com/x/m/play?cid=\(cid)&vid=\(vid)"
        } else if !cid.isEmpty {
            webPage = "https://m.v.qq.com/x/m/play?cid=\(cid)"
        } else {
            webPage = "https://m.v.qq.com/"
        }
        return MGTVResolvedPlayback(
            clipId: cid,
            videoId: vid,
            title: title,
            streams: [],
            headers: [
                "Referer": "https://m.v.qq.com/",
                "Origin": "https://m.v.qq.com"
            ],
            webPageURL: webPage,
            requiresWebKitFallback: true
        )
    }

    public func fetchAccountInfo() async -> MGTVUserAccount {
        let cookie = await currentCookieHeader()
        let hasQQSession = (cookie.contains("p_skey=") || cookie.contains("skey=")) && cookie.contains("uin=")
        let loggedIn = cookie.contains("vqq_vusession=")
            || cookie.contains("vqq_access_token=")
            || cookie.contains("vqq_vuserid=")
            || cookie.contains("main_login=qq")
            || cookie.contains("main_login=wx")
            || hasQQSession
        if loggedIn {
            let loginMethod = cookie.contains("main_login=wx") ? "微信" : ((cookie.contains("main_login=qq") || hasQQSession) ? "QQ" : "腾讯")
            return MGTVUserAccount(
                isLoggedIn: true,
                nickname: "已登录\(loginMethod)视频账号",
                avatarURL: "",
                isVIP: false,
                vipLabel: "已同步腾讯视频本地登录态（自动生效你的会员权益）"
            )
        }
        return MGTVUserAccount(
            isLoggedIn: false,
            nickname: "未登录",
            avatarURL: "",
            isVIP: false,
            vipLabel: "登录你自己的腾讯视频账号以观看会员剧集与高清画质"
        )
    }

    public func signOut() async {
        let store = WKWebsiteDataStore.default()
        let records = await store.dataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes())
        let qqRecords = records.filter { $0.displayName.contains("qq.com") || $0.displayName.contains("gtimg") }
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: qqRecords)
    }
}

/// Pure, unit-testable JSON parser for Tencent Video `pbaccess.video.qq.com` responses.
public enum TencentResponseParser {
    public static func parseChannelFeed(from jsonData: Data, channelId: String) -> (shows: [MGTVShow], subGenres: [MGTVSubGenre]) {
        guard let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let data = root["data"] as? [String: Any],
              let moduleList = data["module_list_datas"] as? [[String: Any]] else {
            return ([], [.all])
        }

        var shows: [MGTVShow] = []
        var seenCids: Set<String> = []
        var subGenres: [MGTVSubGenre] = [.all]
        var seenTags: Set<String> = ["a1", "-1"]

        for ml in moduleList {
            guard let moduleDatas = ml["module_datas"] as? [[String: Any]] else { continue }
            for md in moduleDatas {
                guard let idl = md["item_data_lists"] as? [String: Any],
                      let itemDatas = idl["item_datas"] as? [[String: Any]] else { continue }
                for it in itemDatas {
                    guard let ip = it["item_params"] as? [String: Any] else { continue }

                    // Sub-genre filter chips (`类型` / `分类` -> `itype`)
                    if let idxName = ip["index_name"] as? String,
                       (idxName == "类型" || idxName == "分类"),
                       let optName = ip["option_name"] as? String,
                       let optVal = ip["option_value"] as? String,
                       !optName.isEmpty, optVal != "-1", optName != "类型", optName != "全部",
                       seenTags.insert(optVal).inserted {
                        subGenres.append(MGTVSubGenre(tagId: optVal, tagName: optName))
                        continue
                    }

                    // Show cards
                    guard let cid = ip["cid"] as? String, !cid.isEmpty,
                          let title = ip["title"] as? String, !title.isEmpty,
                          seenCids.insert(cid).inserted else { continue }

                    let vt = normalizeURL((ip["new_pic_vt"] as? String) ?? "")
                    let hz = normalizeURL((ip["new_pic_hz"] as? String) ?? "")
                    let cover = vt.isEmpty ? hz : vt
                    let banner = hz.isEmpty ? cover : hz
                    let sub = ((ip["second_title"] as? String) ?? (ip["sub_title"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let update = ((ip["timelong"] as? String) ?? (ip["latest_mark_label"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let year = extractYear((ip["publish_date"] as? String) ?? (ip["year"] as? String) ?? "")
                    let genre = (ip["main_genre"] as? String) ?? ""
                    let area = (ip["area_name"] as? String) ?? ""
                    let actors = (ip["leading_actor"] as? String) ?? ""
                    let badge = extractUniBadge((ip["uni_imgtag"] as? String) ?? "")
                    let lastVid = (ip["last_vid"] as? String) ?? ""
                    let kinds = [genre, area].filter { !$0.isEmpty }
                    let storyText = actors.isEmpty ? sub : "\(sub)\n主演：\(actors)"

                    shows.append(MGTVShow(
                        clipId: cid,
                        videoId: lastVid,
                        title: title,
                        subtitle: sub,
                        coverURL: cover,
                        bannerURL: banner,
                        badgeText: badge,
                        score: "",
                        updateInfo: update,
                        channelId: channelId,
                        story: storyText,
                        year: year,
                        kinds: kinds,
                        platform: .tencent
                    ))
                }
            }
        }
        return (shows, subGenres)
    }

    public static func parseSearch(from jsonData: Data) -> [MGTVShow] {
        guard let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let data = root["data"] as? [String: Any],
              let areaBoxList = data["areaBoxList"] as? [[String: Any]] else {
            return []
        }

        var results: [MGTVShow] = []
        var seen: Set<String> = []

        for box in areaBoxList {
            guard let itemList = box["itemList"] as? [[String: Any]] else { continue }
            for it in itemList {
                guard let doc = it["doc"] as? [String: Any],
                      let cid = doc["id"] as? String, !cid.isEmpty,
                      let vi = it["videoInfo"] as? [String: Any],
                      let rawTitle = vi["title"] as? String, !rawTitle.isEmpty,
                      seen.insert(cid).inserted else { continue }

                let cleanTitle = rawTitle.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                let cover = normalizeURL((vi["imgUrl"] as? String) ?? "")
                let sub = ((vi["subTitle"] as? String) ?? (vi["titleTag"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let story = ((vi["descrip"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let yearNum = (vi["year"] as? Int) ?? 0
                let year = yearNum > 1900 ? "\(yearNum)" : ""
                let typeName = (vi["typeName"] as? String) ?? ""
                let kinds = typeName.isEmpty ? [] : [typeName]

                results.append(MGTVShow(
                    clipId: cid,
                    videoId: "",
                    title: cleanTitle,
                    subtitle: sub,
                    coverURL: cover,
                    bannerURL: cover,
                    badgeText: typeName.isEmpty ? "腾讯" : typeName,
                    score: "",
                    updateInfo: year,
                    channelId: "100113",
                    story: story,
                    year: year,
                    kinds: kinds,
                    platform: .tencent
                ))
            }
        }
        return results
    }

    public static func parseEpisodesPage(from jsonData: Data, cid fallbackCid: String) -> MGTVEpisodePage {
        guard let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let data = root["data"] as? [String: Any],
              let moduleList = data["module_list_datas"] as? [[String: Any]] else {
            return MGTVEpisodePage(episodes: [], hasMore: false, totalPages: 1)
        }

        var episodes: [MGTVEpisode] = []
        var seenVids: Set<String> = []

        for ml in moduleList {
            guard let moduleDatas = ml["module_datas"] as? [[String: Any]] else { continue }
            for md in moduleDatas {
                guard let idl = md["item_data_lists"] as? [String: Any],
                      let itemDatas = idl["item_datas"] as? [[String: Any]] else { continue }
                for (idx, it) in itemDatas.enumerated() {
                    guard let ip = it["item_params"] as? [String: Any],
                          let vid = ip["vid"] as? String, !vid.isEmpty,
                          seenVids.insert(vid).inserted else { continue }

                    let rawTitle = ((ip["title"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let playTitle = ((ip["play_title"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let durSec = Int((ip["duration"] as? String) ?? "") ?? (ip["duration"] as? Int) ?? 0
                    let durText = durSec > 0 ? String(format: "%02d:%02d", durSec / 60, durSec % 60) : ""
                    let isTrailer = ((ip["is_trailer"] as? String) == "1") || rawTitle.contains("预告") || playTitle.contains("预告")
                    let badge = extractUniBadge((ip["uni_imgtag"] as? String) ?? "")
                    let isVIP = badge.uppercased().contains("VIP") || badge.contains("会员")
                    let cover = normalizeURL((ip["image_url"] as? String) ?? "")

                    let indexLabel: String
                    if Int(rawTitle) != nil {
                        indexLabel = "第\(rawTitle)集"
                    } else {
                        indexLabel = MGTVResponseParser.resolveEpisodeLabel(
                            t1: rawTitle,
                            t2: rawTitle,
                            t3: playTitle,
                            t4: "",
                            intact: isTrailer ? "2" : "1",
                            fallbackIndex: idx + 1
                        )
                    }

                    let subTitle: String
                    if let colon = rawTitle.range(of: "：") ?? rawTitle.range(of: ":") {
                        subTitle = String(rawTitle[colon.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    } else if !playTitle.isEmpty {
                        subTitle = playTitle
                    } else {
                        subTitle = rawTitle
                    }

                    episodes.append(MGTVEpisode(
                        videoId: vid,
                        clipId: fallbackCid,
                        indexLabel: indexLabel,
                        title: rawTitle.isEmpty ? indexLabel : rawTitle,
                        subTitle: subTitle,
                        durationText: durText,
                        coverURL: cover,
                        isVIP: isVIP,
                        isTrailer: isTrailer,
                        platform: .tencent
                    ))
                }
            }
        }

        let hasNext = (data["has_next_page"] as? Bool) ?? (episodes.count >= 50)
        return MGTVEpisodePage(episodes: episodes, hasMore: hasNext, totalPages: hasNext ? 2 : 1)
    }

    private static func extractUniBadge(_ rawJSON: String) -> String {
        guard !rawJSON.isEmpty,
              let data = rawJSON.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ""
        }
        for key in ["tag_2", "tag_1", "tag_3"] {
            if let tag = dict[key] as? [String: Any],
               let text = tag["text"] as? String,
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return text
            }
        }
        return ""
    }

    private static func extractYear(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count >= 4 {
            return String(trimmed.prefix(4))
        }
        return trimmed
    }

    private static func normalizeURL(_ raw: String) -> String {
        if raw.hasPrefix("//") { return "https:" + raw }
        if raw.hasPrefix("http://") { return raw.replacingOccurrences(of: "http://", with: "https://") }
        return raw
    }
}
