import Foundation

/// Active rendered danmaku item positioned on a non-overlapping horizontal lane.
public struct ActiveDanmakuLaneItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let content: String
    public let colorHex: String
    public let lane: Int
    public let progress: Double // 0.0 (entering right edge) -> 1.0 (exiting left edge)
}

/// Pure, deterministic danmaku timeline scheduler preventing lane overlaps (unit-tested in MangoDuoTests).
public struct DanmakuScheduler: Sendable {
    public let items: [MGTVDanmakuItem]
    public let displayDuration: Double
    public let laneCount: Int

    public init(items: [MGTVDanmakuItem], displayDuration: Double = 7.5, laneCount: Int = 6) {
        self.items = items.sorted { $0.timeSeconds < $1.timeSeconds }
        self.displayDuration = max(displayDuration, 2.0)
        self.laneCount = max(laneCount, 1)
    }

    public func activeItems(at currentTime: Double) -> [ActiveDanmakuLaneItem] {
        let minTime = currentTime - displayDuration
        let windowItems = items.filter { $0.timeSeconds >= minTime && $0.timeSeconds <= currentTime }
        guard !windowItems.isEmpty else { return [] }

        var laneLastStartTime = Array(repeating: -Double.greatestFiniteMagnitude, count: laneCount)
        let minLaneSpacing = displayDuration * 0.28
        var active: [ActiveDanmakuLaneItem] = []

        for item in windowItems {
            let elapsed = currentTime - item.timeSeconds
            let progress = min(max(elapsed / displayDuration, 0), 1)

            // Pick the first lane whose previous bullet has cleared enough horizontal distance.
            var assignedLane: Int? = nil
            for laneIdx in 0..<laneCount {
                if item.timeSeconds - laneLastStartTime[laneIdx] >= minLaneSpacing {
                    assignedLane = laneIdx
                    break
                }
            }
            guard let lane = assignedLane else { continue }
            laneLastStartTime[lane] = item.timeSeconds

            active.append(
                ActiveDanmakuLaneItem(
                    id: item.id,
                    content: item.content,
                    colorHex: item.colorHex,
                    lane: lane,
                    progress: progress
                )
            )
        }
        return active
    }
}

/// Fetches minute-sliced danmaku JSON from Mango TV's CDN and caches loaded slices.
@MainActor
public final class MGTVDanmakuService {
    public static let shared = MGTVDanmakuService()
    private var loadedSlices: Set<String> = []
    private var itemsByVideoId: [String: [MGTVDanmakuItem]] = [:]

    public init() {}

    public func reset(videoId: String) {
        itemsByVideoId[videoId] = []
        loadedSlices = loadedSlices.filter { !$0.hasPrefix("\(videoId)-") }
    }

    public func cachedItems(for videoId: String) -> [MGTVDanmakuItem] {
        itemsByVideoId[videoId] ?? []
    }

    public func loadSliceIfNeeded(videoId: String, clipId: String, minuteIndex: Int) async -> [MGTVDanmakuItem] {
        let key = "\(videoId)-\(minuteIndex)"
        if loadedSlices.contains(key) {
            return itemsByVideoId[videoId] ?? []
        }
        loadedSlices.insert(key)

        guard let url = URL(string: "https://galaxy.bz.mgtv.com/rdbarrage?version=2.0.0&vid=\(videoId)&cid=\(clipId)&time=\(minuteIndex * 60000)") else {
            return itemsByVideoId[videoId] ?? []
        }

        var request = URLRequest(url: url)
        request.setValue("https://www.mgtv.com/", forHTTPHeaderField: "Referer")
        request.timeoutInterval = 8

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode == 200 {
                let parsed = MGTVResponseParser.parseDanmakuSlice(from: data)
                var merged = itemsByVideoId[videoId] ?? []
                let existingIds = Set(merged.map(\.id))
                merged.append(contentsOf: parsed.filter { !existingIds.contains($0.id) })
                merged.sort { $0.timeSeconds < $1.timeSeconds }
                itemsByVideoId[videoId] = merged
            }
        } catch {
            // Silently ignore transient slice errors so playback stays uninterrupted.
        }
        return itemsByVideoId[videoId] ?? []
    }

    public func appendLocalDanmaku(videoId: String, content: String, at currentTime: Double) -> [MGTVDanmakuItem] {
        let item = MGTVDanmakuItem(
            id: "local-\(UUID().uuidString)",
            timeSeconds: max(0, currentTime),
            content: content,
            colorHex: "#FF7318",
            isVIP: false
        )
        var merged = itemsByVideoId[videoId] ?? []
        merged.append(item)
        merged.sort { $0.timeSeconds < $1.timeSeconds }
        itemsByVideoId[videoId] = merged
        return merged
    }
}
