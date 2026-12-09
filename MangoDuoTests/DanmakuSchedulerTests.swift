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

    func testDanmakuKeepsStableLaneWhenEarlierBulletExits() {
        let items = [
            MGTVDanmakuItem(id: "first", timeSeconds: 1.0, content: "第一条", colorHex: "#FFFFFF", isVIP: false),
            MGTVDanmakuItem(id: "second", timeSeconds: 1.5, content: "第二条", colorHex: "#FFFFFF", isVIP: false)
        ]
        let scheduler = DanmakuScheduler(items: items, displayDuration: 5.0, laneCount: 4)
        let beforeExit = scheduler.activeItems(at: 4.0)
        let afterExit = scheduler.activeItems(at: 6.2)

        let secondBefore = beforeExit.first(where: { $0.id == "second" })
        let secondAfter = afterExit.first(where: { $0.id == "second" })
        XCTAssertNotNil(secondBefore)
        XCTAssertNotNil(secondAfter)
        XCTAssertEqual(secondBefore?.lane, secondAfter?.lane, "Bullet must never jump lanes mid-flight")
    }
}
