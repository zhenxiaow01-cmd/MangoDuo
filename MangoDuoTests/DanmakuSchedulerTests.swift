import XCTest
@testable import MangoDuo

final class DanmakuSchedulerTests: XCTestCase {
    func testDanmakuAssignsDistinctLanesForSimultaneousBullets() {
        let items = (0..<4).map { idx in
            MGTVDanmakuItem(
                id: "dm-\(idx)",
                timeSeconds: 10.0 + Double(idx) * 0.2,
                content: "高能名场面 \(idx)",
                colorHex: "#FFFFFF",
                isVIP: false
            )
        }
        let scheduler = DanmakuScheduler(items: items, displayDuration: 7.5, laneCount: 6)
        let active = scheduler.activeItems(at: 11.5)

        XCTAssertEqual(active.count, 4)
        let lanes = Set(active.map(\.lane))
        XCTAssertEqual(lanes.count, 4, "Simultaneous bullets should never collide on the same lane")
    }

    func testDanmakuFiltersExpiredAndFutureItems() {
        let items = [
            MGTVDanmakuItem(id: "old", timeSeconds: 1.0, content: "过期弹幕", colorHex: "#FFFFFF", isVIP: false),
            MGTVDanmakuItem(id: "now", timeSeconds: 20.0, content: "当前弹幕", colorHex: "#FF7318", isVIP: true),
            MGTVDanmakuItem(id: "future", timeSeconds: 45.0, content: "未来弹幕", colorHex: "#FFFFFF", isVIP: false)
        ]
        let scheduler = DanmakuScheduler(items: items, displayDuration: 7.5, laneCount: 4)
        let active = scheduler.activeItems(at: 23.0)

        XCTAssertEqual(active.map(\.id), ["now"])
        XCTAssertEqual(active[0].progress, 3.0 / 7.5, accuracy: 0.001)
    }
}
