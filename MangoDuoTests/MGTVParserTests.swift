import XCTest
@testable import MangoDuo

final class MGTVParserTests: XCTestCase {
    func testParseShowsFromHitDocs() {
        let json = """
        {
          "data": {
            "hitDocs": [
              {
                "clipId": "338492",
                "playPartId": "17884122",
                "title": "大侦探",
                "story": "明星推理真人秀",
                "img": "//img.mgtv.com/poster1.jpg",
                "rightCorner": "独播",
                "score": "9.4",
                "updateInfo": "更新至12期"
              }
            ]
          }
        }
        """
        let shows = MGTVResponseParser.parseShows(from: Data(json.utf8), fallbackChannelId: "1")
        XCTAssertEqual(shows.count, 1)
        XCTAssertEqual(shows[0].clipId, "338492")
        XCTAssertEqual(shows[0].videoId, "17884122")
        XCTAssertEqual(shows[0].coverURL, "https://img.mgtv.com/poster1.jpg")
        XCTAssertEqual(shows[0].badgeText, "独播")
    }

    func testParseEpisodesAndVIPFlag() {
        let json = """
        {
          "data": {
            "list": [
              {
                "video_id": "2001",
                "clip_id": "1001",
                "t1": "第1期",
                "t2": "超长纯享版",
                "time": "01:28:10",
                "img": "http://img.mgtv.com/ep1.jpg",
                "isvip": "1",
                "isIntact": "1"
              },
              {
                "video_id": "2002",
                "clip_id": "1001",
                "t1": "第2期预告",
                "t2": "下期抢先看",
                "time": "02:30",
                "img": "",
                "isvip": "0",
                "isIntact": "2"
              }
            ]
          }
        }
        """
        let episodes = MGTVResponseParser.parseEpisodes(from: Data(json.utf8), clipId: "1001")
        XCTAssertEqual(episodes.count, 2)
        XCTAssertTrue(episodes[0].isVIP)
        XCTAssertFalse(episodes[0].isTrailer)
        XCTAssertEqual(episodes[0].coverURL, "https://img.mgtv.com/ep1.jpg")
        XCTAssertTrue(episodes[1].isTrailer)
    }

    func testParsePlaybackRanksHigherQualityFirstAndDetectsDRM() {
        let json = """
        {
          "data": {
            "title": "乘风 第1期",
            "stream_domain": ["https://cdn.mgtv.com"],
            "stream": [
              { "name": "高清", "def": "2", "url": "/hls/540p.m3u8" },
              { "name": "蓝光 1080P", "def": "4", "url": "/hls/1080p.m3u8" },
              { "name": "4K 臻彩", "def": "5", "url": "/hls/drm_4k.m3u8", "isDRM": true }
            ]
          }
        }
        """
        let resolved = MGTVResponseParser.parsePlayback(
            from: Data(json.utf8),
            clipId: "596845",
            videoId: "20451231",
            fallbackTitle: "乘风"
        )
        XCTAssertFalse(resolved.requiresWebKitFallback)
        XCTAssertEqual(resolved.streams.first?.qualityName, "4K 臻彩")
        XCTAssertEqual(resolved.preferredNativeStream?.qualityName, "蓝光 1080P")
        XCTAssertEqual(resolved.preferredNativeStream?.url, "https://cdn.mgtv.com/hls/1080p.m3u8")
    }

    func testParsePlaybackFallsBackToWebKitWhenNoDirectStream() {
        let resolved = MGTVResponseParser.parsePlayback(
            from: Data("{}".utf8),
            clipId: "123",
            videoId: "456",
            fallbackTitle: "测试视频"
        )
        XCTAssertTrue(resolved.requiresWebKitFallback)
        XCTAssertEqual(resolved.webPageURL, "https://www.mgtv.com/b/123/456.html")
    }
}
