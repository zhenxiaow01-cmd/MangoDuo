import XCTest
@testable import MangoDuo

final class MGTVParserTests: XCTestCase {
    func testEncodeTK2ProducesReversedURLSafeBase64() {
        let tk2 = MGTVResponseParser.encodeTK2(did: "test-did-123", timestamp: 1700000000)
        XCTAssertFalse(tk2.isEmpty)
        XCTAssertFalse(tk2.contains("+"))
        XCTAssertFalse(tk2.contains("/"))
        XCTAssertFalse(tk2.contains("="))
    }

    func testParseShowsFromHitDocsWithDictRightCorner() {
        let json = """
        {
          "data": {
            "hitDocs": [
              {
                "clipId": "914227",
                "playPartId": "24786521",
                "title": "后会友期",
                "subtitle": "友情治愈纪实类真人秀",
                "img": "//0img.hitv.com/preview/sp_images/2026/10/13/poster.jpg",
                "imgUrlH": "//0img.hitv.com/preview/sp_images/2026/10/13/banner.jpg",
                "rightCorner": { "color": "#E4B659", "text": "VIP" },
                "updateInfo": "2026-12-04期"
              }
            ]
          }
        }
        """
        let shows = MGTVResponseParser.parseShows(from: Data(json.utf8), fallbackChannelId: "1")
        XCTAssertEqual(shows.count, 1)
        XCTAssertEqual(shows[0].clipId, "914227")
        XCTAssertEqual(shows[0].videoId, "24786521")
        XCTAssertEqual(shows[0].coverURL, "https://0img.hitv.com/preview/sp_images/2026/10/13/poster.jpg")
        XCTAssertEqual(shows[0].bannerURL, "https://0img.hitv.com/preview/sp_images/2026/10/13/banner.jpg")
        XCTAssertEqual(shows[0].badgeText, "VIP")
    }

    func testParseSuggestSearchExtractsShowsAndVideoList() {
        let json = """
        {
          "code": 200,
          "data": {
            "suggest": [
              {
                "img": "https://4img.hitv.com/preview/sp_images/2026/11/30/poster.jpg",
                "title": "大侦探 名侦探的聚会",
                "type": 4,
                "typeName": "节目",
                "url": "//www.mgtv.com/h/927868.html?fpa=se",
                "videoList": [
                  { "title": "名侦探的聚会", "url": "//www.mgtv.com/b/927868/24847092.html?fpa=se" }
                ]
              },
              {
                "cid": 815824,
                "title": "大侦探 第十一季",
                "year": "2026"
              }
            ]
          }
        }
        """
        let results = MGTVResponseParser.parseSuggestSearch(from: Data(json.utf8))
        XCTAssertEqual(results.count, 2)
        XCTAssertEqual(results[0].clipId, "927868")
        XCTAssertEqual(results[0].videoId, "24847092")
        XCTAssertEqual(results[1].clipId, "815824")
    }

    func testParseDanmakuSliceConvertsMillisecondsCorrectly() {
        let json = """
        {
          "status": 0,
          "data": {
            "items": [
              { "ids": "7707130676737158530", "content": "飞雪要幸福", "time": 560 },
              { "ids": "7707130676737158531", "content": "名场面来了", "time": 12500 }
            ]
          }
        }
        """
        let items = MGTVResponseParser.parseDanmakuSlice(from: Data(json.utf8))
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].id, "7707130676737158530")
        XCTAssertEqual(items[0].timeSeconds, 0.56, accuracy: 0.001)
        XCTAssertEqual(items[1].timeSeconds, 12.5, accuracy: 0.001)
    }

    func testParsePlaybackRanksHigherQualityFirstAndMarksVIPLocked() {
        let json = """
        {
          "data": {
            "title": "后会友期",
            "stream_domain": ["https://web-disp.titan.mgtv.com"],
            "stream": [
              { "name": "标清", "def": "1", "url": "/atcl?pm2=abc" },
              { "name": "高清", "def": "2", "url": "/atcl?pm2=def" },
              { "name": "蓝光 1080P", "def": "4", "url": "" }
            ]
          }
        }
        """
        let resolved = MGTVResponseParser.parsePlayback(
            from: Data(json.utf8),
            clipId: "914227",
            videoId: "24786521",
            fallbackTitle: "后会友期"
        )
        XCTAssertFalse(resolved.requiresWebKitFallback)
        XCTAssertTrue(resolved.streams.first?.isVIPLocked == true)
        XCTAssertEqual(resolved.preferredNativeStream?.qualityName, "高清")
        XCTAssertEqual(resolved.preferredNativeStream?.url, "https://web-disp.titan.mgtv.com/atcl?pm2=def")
    }

    func testEpisodeLabelDistinguishesVarietyQiShangXiaAndTrailers() {
        let ep9Top = MGTVResponseParser.resolveEpisodeLabel(
            t1: "29",
            t2: "第9期上：我们都想往前走",
            t3: "后会友期 第9期上：我们都想往前走",
            t4: "2026-12-10",
            intact: "1",
            fallbackIndex: 29
        )
        XCTAssertEqual(ep9Top, "第9期上")

        let ep9Bottom = MGTVResponseParser.resolveEpisodeLabel(
            t1: "30",
            t2: "第9期下：最大的心结",
            t3: "后会友期 第9期下：最大的心结",
            t4: "2026-12-10",
            intact: "1",
            fallbackIndex: 30
        )
        XCTAssertEqual(ep9Bottom, "第9期下")

        let previewBonus = MGTVResponseParser.resolveEpisodeLabel(
            t1: "28",
            t2: "抢鲜版：张萌劝马天宇上恋综",
            t3: "后会友期 第7期抢鲜版",
            t4: "2026-12-04",
            intact: "1",
            fallbackIndex: 28
        )
        XCTAssertEqual(previewBonus, "抢鲜第7期")

        let shortTrailer = MGTVResponseParser.resolveEpisodeLabel(
            t1: "",
            t2: "青稚白小纯共同下厨",
            t3: "",
            t4: "2026-12-17",
            intact: "3",
            fallbackIndex: 31
        )
        XCTAssertEqual(shortTrailer, "下期预告")

        let dramaLabel = MGTVResponseParser.resolveEpisodeLabel(
            t1: "2",
            t2: "云似假扮姐姐复仇楚王府",
            t3: "天命·成凰 第2集",
            t4: "第2集",
            intact: "1",
            fallbackIndex: 2
        )
        XCTAssertEqual(dramaLabel, "第2集")
    }

    func testParsePlaybackFallsBackToMobileWebKitWhenEmpty() {
        let resolved = MGTVResponseParser.parsePlayback(
            from: Data("{}".utf8),
            clipId: "123",
            videoId: "456",
            fallbackTitle: "测试视频"
        )
        XCTAssertTrue(resolved.requiresWebKitFallback)
        XCTAssertEqual(resolved.webPageURL, "https://m.mgtv.com/b/123/456.html")
    }

    func testParseChannelSubGenresAndShowStoryKinds() {
        let configJSON = """
        {
          "code": 200,
          "data": {
            "listItems": [
              {
                "eName": "kind",
                "items": [
                  { "tagId": "a1", "tagName": "全部" },
                  { "tagId": "8", "tagName": "音乐" },
                  { "tagId": "3075", "tagName": "推理" }
                ]
              }
            ]
          }
        }
        """
        let genres = MGTVResponseParser.parseChannelSubGenres(from: Data(configJSON.utf8))
        XCTAssertEqual(genres.count, 3)
        XCTAssertEqual(genres[0].tagId, "a1")
        XCTAssertEqual(genres[1].tagName, "音乐")
        XCTAssertEqual(genres[2].tagId, "3075")

        let showJSON = """
        {
          "data": {
            "hitDocs": [
              {
                "clipId": "893106",
                "playPartId": "24826036",
                "title": "花儿与少年2026",
                "subtitle": "游学文化互动直播节目",
                "story": "跨代际游学之旅",
                "year": "2026",
                "kind": ["芒果出品", "真人秀", "文化"]
              }
            ]
          }
        }
        """
        let shows = MGTVResponseParser.parseShows(from: Data(showJSON.utf8), fallbackChannelId: "1")
        XCTAssertEqual(shows.first?.story, "跨代际游学之旅")
        XCTAssertEqual(shows.first?.year, "2026")
        XCTAssertEqual(shows.first?.kinds, ["芒果出品", "真人秀", "文化"])
    }

    func testStreamSelectionResolverRespectsExplicitLock() {
        let s4k = MGTVStreamOption(qualityName: "4K 臻彩", definitionCode: "5", url: "https://a/4k.m3u8", isDRM: false)
        let s1080 = MGTVStreamOption(qualityName: "蓝光 1080P", definitionCode: "4", url: "https://a/1080.m3u8", isDRM: false)
        let s720 = MGTVStreamOption(qualityName: "超清 720P", definitionCode: "3", url: "https://a/720.m3u8", isDRM: false)

        let ordered = StreamSelectionResolver.orderNativeStreams(
            from: [s4k, s1080, s720],
            lockedQualityName: "超清 720P",
            preferredQualityName: "蓝光 1080P"
        )
        XCTAssertEqual(ordered.first?.qualityName, "超清 720P")
        XCTAssertEqual(ordered.count, 3)
    }

    @MainActor
    func testScreenAwakeGuardReferenceCountsCleanly() {
        var appliedStates: [Bool] = []
        let guardObj = ScreenAwakeGuard(applyIdleTimer: { appliedStates.append($0) })

        guardObj.acquire(reason: "player.active")
        guardObj.acquire(reason: "tabletop.active")
        XCTAssertTrue(guardObj.isKeepingAwake)
        XCTAssertEqual(guardObj.activeReasonCount, 2)
        XCTAssertEqual(appliedStates, [true])

        guardObj.release(reason: "player.active")
        XCTAssertTrue(guardObj.isKeepingAwake)
        XCTAssertEqual(appliedStates, [true])

        guardObj.release(reason: "tabletop.active")
        XCTAssertFalse(guardObj.isKeepingAwake)
        XCTAssertEqual(appliedStates, [true, false])
    }

    func testVarietySpinoffLabelDoesNotBecomeBogusEpisodeNumber() {
        let label = MGTVResponseParser.resolveEpisodeLabel(
            t1: "33",
            t2: "真心话：许飞｜我找到了答案",
            t3: "后会友期 真心话第1期：许飞 我找到了答案",
            t4: "2026-12-15",
            intact: "1",
            fallbackIndex: 33
        )
        XCTAssertEqual(label, "真心话第1期")

        let ep = MGTVEpisode(
            videoId: "24889103",
            clipId: "914227",
            indexLabel: label,
            title: "真心话：许飞｜我找到了答案",
            subTitle: "许飞｜我找到了答案",
            durationText: "35:43",
            coverURL: "",
            isVIP: true,
            isTrailer: false
        )
        XCTAssertTrue(ep.isBonusOrExtra)
        XCTAssertFalse(ep.isMainFeature)
    }

    func testTencentParsersAndLegacyShowMigration() throws {
        let ids1 = MGTVResponseParser.extractTencentIDs(from: "https://v.qq.com/x/cover/mzc0020020cyvqh/r00418ld4f2.html")
        XCTAssertEqual(ids1?.clipId, "mzc0020020cyvqh")
        XCTAssertEqual(ids1?.videoId, "r00418ld4f2")

        let ids2 = MGTVResponseParser.extractTencentIDs(from: "https://m.v.qq.com/x/m/play?cid=mzc002001bk7moh&vid=r4102opm7x3")
        XCTAssertEqual(ids2?.clipId, "mzc002001bk7moh")
        XCTAssertEqual(ids2?.videoId, "r4102opm7x3")

        // Verify legacy persisted MGTVShow without `platform` decodes cleanly as `.mgtv`
        let legacyJSON = """
        {
          "clipId": "914227",
          "videoId": "24786521",
          "title": "后会友期",
          "subtitle": "真人秀",
          "coverURL": "https://example.com/a.jpg",
          "bannerURL": "https://example.com/a.jpg",
          "badgeText": "VIP",
          "score": "",
          "updateInfo": "第10期",
          "channelId": "1"
        }
        """
        let decoded = try JSONDecoder().decode(MGTVShow.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.platform, .mgtv)
        XCTAssertEqual(decoded.clipId, "914227")

        let tencentEpJSON = """
        {
          "data": {
            "module_list_datas": [{
              "module_datas": [{
                "item_data_lists": {
                  "item_datas": [
                    {
                      "item_params": {
                        "vid": "r4102opm7x3",
                        "title": "第1期上：出发团变落汤鸡",
                        "play_title": "现在就出发 第1期上",
                        "duration": "5417",
                        "is_trailer": "0"
                      }
                    }
                  ]
                }
              }]
            }]
          }
        }
        """
        let epPage = TencentResponseParser.parseEpisodesPage(from: Data(tencentEpJSON.utf8), cid: "mzc002001bk7moh")
        XCTAssertEqual(epPage.episodes.count, 1)
        XCTAssertEqual(epPage.episodes[0].platform, .tencent)
        XCTAssertEqual(epPage.episodes[0].indexLabel, "第1期上")
        XCTAssertEqual(epPage.episodes[0].durationText, "90:17")
    }
}
