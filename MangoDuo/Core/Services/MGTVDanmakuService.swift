import Foundation

/// Active rendered danmaku item positioned on a stable, non-overlapping horizontal lane.
public struct ActiveDanmakuLaneItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let content: String
    public let colorHex: String
    public let lane: Int
    public let progress: Double // 0.0 (entering right edge) -> 1.0 (exiting left edge)
}

/// Pre-assigned danmaku entry with a permanent lane so bullets NEVER jump vertically mid-flight.
public struct ScheduledDanmakuItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let timeSeconds: Double
    public let content: String
    public let colorHex: String
    public let lane: Int
    public let duration: Double
}

/// Pure, deterministic, O(log N) danmaku timeline scheduler:
/// - Pre-assigns stable non-overlapping lanes ONCE when items/lanes change (zero vertical lane jumping!)
/// - Uses binary search in `activeItems(at:)` so 120Hz rendering does near-zero work per frame.
public struct DanmakuScheduler: Sendable {
    public let scheduled: [ScheduledDanmakuItem]
    public let displayDuration: Double
    public let laneCount: Int

    public init(items: [MGTVDanmakuItem], displayDuration: Double = 8.0, laneCount: Int = 6) {
        let sorted = items.sorted { $0.timeSeconds < $1.timeSeconds }
        let baseDur = max(displayDuration, 2.0)
        let lanes = max(laneCount, 1)
        self.displayDuration = baseDur
        self.laneCount = lanes

        // Pre-allocate stable lanes across the entire timeline so a bullet keeps its exact Y-row
        // from the moment it enters the right edge until it exits the left edge.
        var laneAvailableAt = Array(repeating: -Double.greatestFiniteMagnitude, count: lanes)
        var result: [ScheduledDanmakuItem] = []
        result.reserveCapacity(sorted.count)

        for item in sorted {
            // Longer bullets stay slightly faster-paced while keeping smooth readable travel time.
            let charFactor = min(Double(item.content.count) * 0.06, 1.4)
            let minGap = baseDur * 0.24 + charFactor

            var bestLane: Int? = nil
            for idx in 0..<lanes {
                if item.timeSeconds >= laneAvailableAt[idx] {
                    bestLane = idx
                    break
                }
            }
            guard let chosenLane = bestLane else { continue }
            laneAvailableAt[chosenLane] = item.timeSeconds + minGap

            result.append(
                ScheduledDanmakuItem(
                    id: item.id,
                    timeSeconds: item.timeSeconds,
                    content: item.content,
                    colorHex: item.colorHex,
                    lane: chosenLane,
                    duration: baseDur
                )
            )
        }
        self.scheduled = result
    }

    public func activeItems(at currentTime: Double) -> [ActiveDanmakuLaneItem] {
        guard !scheduled.isEmpty else { return [] }
        let minTime = currentTime - displayDuration

        // Binary search for the first bullet with timeSeconds >= minTime.
        var lo = 0
        var hi = scheduled.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if scheduled[mid].timeSeconds < minTime {
                lo = mid + 1
            } else {
                hi = mid
            }
        }

        var active: [ActiveDanmakuLaneItem] = []
        var idx = lo
        while idx < scheduled.count {
            let item = scheduled[idx]
            if item.timeSeconds > currentTime { break }
            let elapsed = currentTime - item.timeSeconds
            let progress = min(max(elapsed / item.duration, 0), 1)
            active.append(
                ActiveDanmakuLaneItem(
                    id: item.id,
                    content: item.content,
                    colorHex: item.colorHex,
                    lane: item.lane,
                    progress: progress
                )
            )
            idx += 1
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
