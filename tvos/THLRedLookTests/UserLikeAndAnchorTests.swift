import XCTest
@testable import THLRedLookFramework

final class UserLikeAndAnchorTests: XCTestCase {
    private var mockDrama: Drama {
        Drama(
            id: "hongguo:test_drama_1001",
            source: "hongguo",
            sourceId: "test_drama_1001",
            title: "霸道总裁爱上我",
            description: "主演: 林主播\n经典短剧测试",
            cover: "https://example.com/cover.jpg",
            episodes: 80,
            tags: ["甜宠", "都市"]
        )
    }

    override func setUp() async throws {
        try await super.setUp()
        await MainActor.run {
            UserLikeStore.shared.clearAll()
            AnchorFollowStore.shared.clearAll()
        }
    }

    func testNoLocalStoragePersistence() async throws {
        // 验证系统绝对不在 UserDefaults 中持久化点赞与关注
        XCTAssertNil(UserDefaults.standard.data(forKey: "thl_user_liked_records_v1"))
        XCTAssertNil(UserDefaults.standard.data(forKey: "thl_followed_anchors_v1"))
    }

    func testAnchorServiceExtraction() async throws {
        let anchors = await AnchorService.shared.fetchAnchors(for: mockDrama)
        XCTAssertFalse(anchors.isEmpty)
        let anchor = anchors[0]
        XCTAssertEqual(anchor.name, "林主播")
        XCTAssertTrue(anchor.dramas.contains(where: { $0.id == mockDrama.id }))
        XCTAssertEqual(anchor.following, false)
    }

    func testLibraryViewModelWithoutLoginReturnsEmpty() async throws {
        let (likedCount, anchorCount) = await MainActor.run { () -> (Int, Int) in
            let vm = LibraryViewModel()
            return (vm.likedList.count, vm.followedAnchorsList.count)
        }
        XCTAssertEqual(likedCount, 0)
        XCTAssertEqual(anchorCount, 0)
    }

    func testLibraryViewModelEmptyAnchorsDoesNotInfiniteRefresh() async throws {
        let model = await MainActor.run { LibraryViewModel() }
        await MainActor.run {
            model.isAccountAvailable = { true }
        }
        var requestCount = 0
        await MainActor.run {
            model.followingRequest = { _, _ in
                requestCount += 1
                return HongguoCollectionPage(items: [], hasMore: false, nextOffset: nil)
            }
        }
        // 第一次正常加载，获取空数据
        await model.loadAccount(.anchors)
        let (anchorsCount1, isLoading1) = await MainActor.run {
            (model.followedAnchorsList.count, model.loadingTabs.contains(.anchors))
        }
        XCTAssertEqual(anchorsCount1, 0)
        XCTAssertFalse(isLoading1, "空数据加载完成后 loading 必须已解除")
        XCTAssertEqual(requestCount, 1)

        // 空数据状态下非 refresh 再次调用 loadAccount，应该被 loadedTabs 保护，不应重复请求
        await model.loadAccount(.anchors)
        let (anchorsCount2, isLoading2) = await MainActor.run {
            (model.followedAnchorsList.count, model.loadingTabs.contains(.anchors))
        }
        XCTAssertEqual(anchorsCount2, 0)
        XCTAssertFalse(isLoading2)
        XCTAssertEqual(requestCount, 1, "空数据不应反复发起刷新请求")

        // 显式点击刷新时，才应该再次发起请求
        await model.loadAccount(.anchors, refresh: true)
        XCTAssertEqual(requestCount, 2, "显式 refresh 才允许重新请求")
    }

    func testDramaMetricNumberFormatting() {
        XCTAssertEqual(Drama.formatMetricNumber("38355951"), "3836万")
        XCTAssertEqual(Drama.formatMetricNumber("1370812"), "137.1万")
        XCTAssertEqual(Drama.formatMetricNumber("29311471"), "2931万")
        XCTAssertEqual(Drama.formatMetricNumber("779170"), "77.9万")
        XCTAssertEqual(Drama.formatMetricNumber("441557"), "44.2万")
        XCTAssertEqual(Drama.formatMetricNumber("82395790"), "8240万")
        XCTAssertEqual(Drama.formatMetricNumber("9527"), "9527")
        XCTAssertEqual(Drama.formatMetricNumber("10000"), "1万")
        XCTAssertEqual(Drama.formatMetricNumber("100000000"), "1亿")
        XCTAssertEqual(Drama.formatMetricNumber("120000000"), "1.2亿")
        XCTAssertEqual(Drama.formatMetricNumber("38355951次播放"), "3836万")
        XCTAssertEqual(Drama.formatMetricNumber("12.3456万"), "12.3万")
        XCTAssertEqual(Drama.formatMetricNumber("0"), "")
        XCTAssertEqual(Drama.formatMetricNumber(""), "")
    }

    func testSubscribeItemModelAndLibraryReservationsFilter() async throws {
        let comingRow: [String: Any] = [
            "itemId": "7600680161347898430",
            "title": "女相师2",
            "subtitle": "2026-12-01",
            "isOnline": false,
            "releaseStatus": "upcoming",
            "onlineDate": "2026-12-01",
            "heat": "1285000",
            "episodes": 0,
            "tags": ["古装", "大女主"]
        ]
        let onlineRow: [String: Any] = [
            "itemId": "7638987534483082265",
            "title": "盛世荣宠",
            "subtitle": "已上线 · 全 80 集",
            "isOnline": true,
            "releaseStatus": "finished",
            "episodes": 80
        ]
        let comingItem = HongguoSubscribeItem(row: comingRow, isOnlineTab: false)
        let onlineItem = HongguoSubscribeItem(row: onlineRow, isOnlineTab: true)
        XCTAssertNotNil(comingItem)
        XCTAssertNotNil(onlineItem)
        XCTAssertEqual(comingItem?.drama.releaseStatus, "upcoming")
        XCTAssertEqual(comingItem?.drama.onlineDate, "2026-12-01")
        XCTAssertEqual(onlineItem?.drama.episodes, 80)

        let model = await MainActor.run { LibraryViewModel() }
        await MainActor.run {
            model.isAccountAvailable = { true }
            model.reserveRequest = { _, isOnline in
                if isOnline {
                    return HongguoCollectionPage(items: [onlineItem!], hasMore: false, nextOffset: nil)
                }
                return HongguoCollectionPage(items: [comingItem!], hasMore: false, nextOffset: nil)
            }
        }
        await model.loadAccount(.reservations)
        let comingCount = await MainActor.run { model.reservedList.count }
        XCTAssertEqual(comingCount, 1)

        await MainActor.run { model.switchReserveFilter(true) }
        try? await Task.sleep(nanoseconds: 150_000_000)
        let (isOnlineTab, onlineTitle) = await MainActor.run {
            (model.selectedReserveOnline, model.reservedList.first?.title)
        }
        XCTAssertTrue(isOnlineTab)
        XCTAssertEqual(onlineTitle, "盛世荣宠")
    }

    func testDramaDisplaySubtitleFormatted() {
        let dramaViews = Drama(id: "test_views", title: "测试长数字播放量", views: "38355951")
        XCTAssertEqual(dramaViews.displaySubtitle, "👁 3836万")

        let dramaHeat = Drama(id: "test_heat", title: "测试长数字热度", heat: "1370812")
        XCTAssertEqual(dramaHeat.displaySubtitle, "🔥 137.1万")

        let dramaEp = Drama(id: "test_ep", title: "测试集数", episodes: 80)
        XCTAssertEqual(dramaEp.displaySubtitle, "共 80 集")
    }

    func testLibraryRemoveReservationUsesDeleteSubscribeForBothComingAndOnlineAndKeepsOnError() async throws {
        let comingItem = HongguoSubscribeItem(row: [
            "itemId": "7600680161347898430",
            "title": "待上线取消预约剧",
            "isOnline": false,
            "releaseStatus": "upcoming"
        ], isOnlineTab: false)!
        let onlineItem = HongguoSubscribeItem(row: [
            "itemId": "7638987534483082265",
            "title": "已上线移除记录剧",
            "isOnline": true,
            "releaseStatus": "finished",
            "episodes": 60
        ], isOnlineTab: true)!

        var deleteCalls: [([String], Bool)] = []
        var shouldFail = false
        let model = await MainActor.run { LibraryViewModel() }
        await MainActor.run {
            model.isAccountAvailable = { true }
            model.reserveRequest = { _, isOnline in
                let deleted = Set(deleteCalls.flatMap(\.0))
                if isOnline {
                    return HongguoCollectionPage(
                        items: deleted.contains(onlineItem.itemId) ? [] : [onlineItem],
                        hasMore: false,
                        nextOffset: nil
                    )
                }
                return HongguoCollectionPage(
                    items: deleted.contains(comingItem.itemId) ? [] : [comingItem],
                    hasMore: false,
                    nextOffset: nil
                )
            }
            model.removeReserveRequest = { ids, isOnline in
                deleteCalls.append((ids, isOnline))
                if shouldFail { throw HongguoAccountError.subscribeSecurity }
            }
        }

        await model.loadAccount(.reservations)
        shouldFail = true
        do {
            try await model.removeReservation(comingItem)
            XCTFail("删除失败时应抛出异常")
        } catch let error as HongguoAccountError {
            XCTAssertEqual(error, .subscribeSecurity)
        }
        let comingAfterFail = await MainActor.run { model.reservedList.count }
        XCTAssertEqual(comingAfterFail, 1, "取消预约报错时不应误移除本地条目")

        shouldFail = false
        try await model.removeReservation(comingItem)
        XCTAssertEqual(deleteCalls.last?.0, ["7600680161347898430"])
        XCTAssertEqual(deleteCalls.last?.1, false)
        let comingAfterSuccess = await MainActor.run { model.reservedList.count }
        XCTAssertEqual(comingAfterSuccess, 0)

        await MainActor.run { model.switchReserveFilter(true) }
        try? await Task.sleep(nanoseconds: 150_000_000)
        try await model.removeReservation(onlineItem)
        XCTAssertEqual(deleteCalls.last?.0, ["7638987534483082265"])
        XCTAssertEqual(deleteCalls.last?.1, true)
    }

    func testSubscribeDeleteAcceptsJsonStringItemIdsInNativeBridge() async throws {
        final class StubURLProtocol: URLProtocol {
            override class func canInit(with request: URLRequest) -> Bool { true }
            override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
            override func startLoading() {
                let body = "{\"device_id_str\":\"7345678901234567100\",\"install_id_str\":\"7345678901234567200\"}"
                let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data(body.utf8))
                client?.urlProtocolDidFinishLoading(self)
            }
            override func stopLoading() {}
        }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let bridge = NativeBridge(baseDirectory: tempDir, httpSession: session, persistentDeviceSession: false)
        let idsData = try JSONSerialization.data(withJSONObject: ["7600680161347898430"])
        let idsJson = String(data: idsData, encoding: .utf8)!
        let cmd = try await bridge.accountRequest("subscribeDelete", payload: [
            "itemIds": idsJson,
            "isOnline": "false",
            "tabType": "13"
        ])
        let urlString = cmd["url"] as? String ?? ""
        let url = URL(string: urlString)
        XCTAssertEqual(url?.host, "reading.snssdk.com")
        XCTAssertEqual(url?.path, "/reading/user/subscribe/delete/v")
        let bodyString = cmd["body"] as? String ?? ""
        let bodyData = try XCTUnwrap(bodyString.data(using: .utf8))
        let bodyObj = try XCTUnwrap(try JSONSerialization.jsonObject(with: bodyData) as? [String: Any])
        let itemIds = (bodyObj["item_id"] as? [NSNumber])?.map { $0.int64Value }
        XCTAssertEqual(itemIds, [7600680161347898430])
        XCTAssertEqual(bodyObj["is_online"] as? Bool, false)
        XCTAssertEqual(bodyObj["tab_type"] as? Int, 13)

        let parsed = try await bridge.accountParse(
            "subscribeDelete",
            body: "{\"code\":0,\"data\":{\"StatusMessage\":\"\",\"StatusCode\":0,\"del_fail_list\":[]},\"message\":\"SUCCESS\"}"
        )
        XCTAssertEqual(parsed["valid"] as? Bool, true)

        do {
            _ = try await bridge.accountParse(
                "subscribeAction",
                body: "{\"code\":101144,\"message\":\"HIT_SHARK_RULE\",\"data\":null}"
            )
            XCTFail("101144 应映射为 subscribeSecurity")
        } catch let error as HongguoAccountError {
            XCTAssertEqual(error, .subscribeSecurity)
        }
    }

    @MainActor
    func testLibraryLoadingPresentationNeverShowsDualLoading() async throws {
        XCTAssertEqual(
            LibraryLoadingPresentation.resolve(officialAccount: true, isListEmpty: true, isLoading: true, isRefreshing: true),
            .emptyCentered
        )
        XCTAssertFalse(
            LibraryLoadingPresentation.showsBottomLoadMore(officialAccount: true, hasMore: true, hasError: false, isListEmpty: true, isLoading: true, isRefreshing: true)
        )

        XCTAssertEqual(
            LibraryLoadingPresentation.resolve(officialAccount: true, isListEmpty: false, isLoading: true, isRefreshing: true),
            .inlineRefresh
        )
        XCTAssertFalse(
            LibraryLoadingPresentation.showsBottomLoadMore(officialAccount: true, hasMore: true, hasError: false, isListEmpty: false, isLoading: true, isRefreshing: true)
        )

        XCTAssertEqual(
            LibraryLoadingPresentation.resolve(officialAccount: true, isListEmpty: false, isLoading: true, isRefreshing: false),
            .none
        )
        XCTAssertTrue(
            LibraryLoadingPresentation.showsBottomLoadMore(officialAccount: true, hasMore: true, hasError: false, isListEmpty: false, isLoading: true, isRefreshing: false)
        )

        let model = LibraryViewModel()
        model.isAccountAvailable = { true }
        var firstContinuation: CheckedContinuation<HongguoCollectionPage<Anchor>, Error>?
        var refreshContinuation: CheckedContinuation<HongguoCollectionPage<Anchor>, Error>?
        var moreContinuation: CheckedContinuation<HongguoCollectionPage<Anchor>, Error>?
        var step = 0
        model.followingRequest = { _, _ in
            step += 1
            if step == 1 {
                return try await withCheckedThrowingContinuation { firstContinuation = $0 }
            }
            if step == 2 {
                return try await withCheckedThrowingContinuation { moreContinuation = $0 }
            }
            return try await withCheckedThrowingContinuation { refreshContinuation = $0 }
        }

        let initialTask = Task { await model.loadAccount(.anchors) }
        await Task.yield()
        XCTAssertTrue(model.isRefreshing(.anchors))
        XCTAssertEqual(
            LibraryLoadingPresentation.resolve(officialAccount: true, isListEmpty: model.followedAnchorsList.isEmpty, isLoading: model.loadingTabs.contains(.anchors), isRefreshing: model.isRefreshing(.anchors)),
            .emptyCentered
        )
        firstContinuation?.resume(returning: HongguoCollectionPage(items: [Anchor(id: "a1", name: "主播1")], hasMore: true, nextOffset: 10))
        await initialTask.value
        XCTAssertFalse(model.loadingTabs.contains(.anchors))

        let moreTask = Task { await model.loadAccount(.anchors, more: true) }
        await Task.yield()
        XCTAssertTrue(model.loadingTabs.contains(.anchors))
        XCTAssertTrue(model.loadingMoreTabs.contains(.anchors))
        XCTAssertFalse(model.isRefreshing(.anchors))
        XCTAssertEqual(
            LibraryLoadingPresentation.resolve(officialAccount: true, isListEmpty: model.followedAnchorsList.isEmpty, isLoading: model.loadingTabs.contains(.anchors), isRefreshing: model.isRefreshing(.anchors)),
            .none
        )
        XCTAssertTrue(
            LibraryLoadingPresentation.showsBottomLoadMore(officialAccount: true, hasMore: model.moreTabs.contains(.anchors), hasError: false, isListEmpty: model.followedAnchorsList.isEmpty, isLoading: model.loadingTabs.contains(.anchors), isRefreshing: model.isRefreshing(.anchors))
        )
        moreContinuation?.resume(returning: HongguoCollectionPage(items: [Anchor(id: "a2", name: "主播2")], hasMore: true, nextOffset: 20))
        await moreTask.value

        let refreshTask = Task { await model.loadAccount(.anchors, refresh: true) }
        await Task.yield()
        XCTAssertTrue(model.isRefreshing(.anchors))
        XCTAssertFalse(model.loadingMoreTabs.contains(.anchors))
        XCTAssertEqual(
            LibraryLoadingPresentation.resolve(officialAccount: true, isListEmpty: model.followedAnchorsList.isEmpty, isLoading: model.loadingTabs.contains(.anchors), isRefreshing: model.isRefreshing(.anchors)),
            .inlineRefresh
        )
        XCTAssertFalse(
            LibraryLoadingPresentation.showsBottomLoadMore(officialAccount: true, hasMore: model.moreTabs.contains(.anchors), hasError: false, isListEmpty: model.followedAnchorsList.isEmpty, isLoading: model.loadingTabs.contains(.anchors), isRefreshing: model.isRefreshing(.anchors))
        )
        refreshContinuation?.resume(returning: HongguoCollectionPage(items: [Anchor(id: "a1", name: "主播1")], hasMore: false, nextOffset: nil))
        await refreshTask.value
    }

    func testLibraryRefreshButtonFocusRouting() {
        let refreshAction = LibraryFocusRouter.topActionTarget(officialAccount: true, tab: .liked, hasEntries: false)
        XCTAssertEqual(refreshAction, .refresh)

        XCTAssertEqual(
            LibraryFocusRouter.accountDownTarget(topAction: refreshAction, inlineFilter: nil, firstCard: .card("c1"), isEmptyLoading: false, tab: .liked),
            .refresh
        )
        XCTAssertEqual(
            LibraryFocusRouter.topActionDownTarget(inlineFilter: nil, firstCard: .card("c1"), isEmptyLoading: false, tab: .liked),
            .card("c1")
        )
        XCTAssertEqual(
            LibraryFocusRouter.contentUpTarget(inlineFilter: nil, topAction: refreshAction),
            .refresh
        )

        let reserveFilter = LibraryFocusRouter.inlineFilterTarget(officialAccount: true, tab: .reservations, reserveOnline: false, followFilter: .none)
        XCTAssertEqual(reserveFilter, .reservationFilter(false))
        XCTAssertEqual(
            LibraryFocusRouter.topActionDownTarget(inlineFilter: reserveFilter, firstCard: .card("r1"), isEmptyLoading: false, tab: .reservations),
            .reservationFilter(false)
        )
        XCTAssertEqual(
            LibraryFocusRouter.contentUpTarget(inlineFilter: reserveFilter, topAction: refreshAction),
            .reservationFilter(false)
        )
        XCTAssertEqual(
            LibraryFocusRouter.filterUpTarget(topAction: refreshAction),
            .refresh
        )

        let guestHistoryEmptyAction = LibraryFocusRouter.topActionTarget(officialAccount: false, tab: .history, hasEntries: false)
        XCTAssertNil(guestHistoryEmptyAction)
        XCTAssertEqual(
            LibraryFocusRouter.contentUpTarget(inlineFilter: nil, topAction: guestHistoryEmptyAction),
            .account
        )
        XCTAssertEqual(
            LibraryFocusRouter.sidebarRightTarget(isEmptyLoading: true, inlineFilter: nil, topAction: .refresh, firstCard: .emptyAction),
            .refresh
        )
    }

    func testWatchEntryProgressLabelFormatsWatchTimestamp() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 8 * 3600))

        func makeDate(year: Int, month: Int, day: Int, hour: Int, minute: Int) throws -> Date {
            let comps = DateComponents(calendar: calendar, timeZone: calendar.timeZone, year: year, month: month, day: day, hour: hour, minute: minute)
            return try XCTUnwrap(comps.date)
        }

        let now = try makeDate(year: 2026, month: 12, day: 7, hour: 14, minute: 0)
        let drama = Drama(id: "watch_time_test", title: "测试短剧", episodes: 60)

        let todayEntry = WatchEntry(drama: drama, episode: 12, position: 45, duration: 100, updatedAt: try makeDate(year: 2026, month: 12, day: 7, hour: 9, minute: 5))
        XCTAssertEqual(todayEntry.progressPercent, 0.45, accuracy: 0.001)
        XCTAssertEqual(todayEntry.progressLabel(relativeTo: now, calendar: calendar), "第 12 集 · 今天 09:05")

        let yesterdayEntry = WatchEntry(drama: drama, episode: 8, position: 100, duration: 100, updatedAt: try makeDate(year: 2026, month: 12, day: 6, hour: 21, minute: 30))
        XCTAssertEqual(yesterdayEntry.progressPercent, 1.0, accuracy: 0.001)
        XCTAssertEqual(yesterdayEntry.progressLabel(relativeTo: now, calendar: calendar), "第 8 集 · 昨天 21:30")

        let sameYearEntry = WatchEntry(drama: drama, episode: 3, position: 20, duration: 100, updatedAt: try makeDate(year: 2026, month: 11, day: 18, hour: 18, minute: 8))
        XCTAssertEqual(sameYearEntry.progressLabel(relativeTo: now, calendar: calendar), "第 3 集 · 11-18 18:08")

        let prevYearEntry = WatchEntry(drama: drama, episode: 1, position: 15, duration: 100, updatedAt: try makeDate(year: 2025, month: 12, day: 31, hour: 23, minute: 59))
        XCTAssertEqual(prevYearEntry.progressLabel(relativeTo: now, calendar: calendar), "第 1 集 · 25-12-31 23:59")

        let noEpisodeEntry = WatchEntry(drama: drama, episode: 0, position: 15, duration: 100, updatedAt: try makeDate(year: 2026, month: 12, day: 7, hour: 13, minute: 15))
        XCTAssertEqual(noEpisodeEntry.progressLabel(relativeTo: now, calendar: calendar), "今天 13:15")

        let invalidTimeEntry = WatchEntry(drama: drama, episode: 5, position: 50, duration: 100, updatedAt: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(invalidTimeEntry.progressLabel(relativeTo: now, calendar: calendar), "第 5 集 · 看到 50%")
    }

    func testLibraryViewModelIgnoresCancellationAndAllowsSubsequentLoad() async throws {
        let model = await MainActor.run { LibraryViewModel() }
        await MainActor.run {
            model.isAccountAvailable = { true }
        }
        var attempts = 0
        await MainActor.run {
            model.likesRequest = { _ in
                attempts += 1
                if attempts == 1 {
                    throw HongguoAccountError.preparation("CANCELLED")
                }
                if attempts == 2 {
                    throw HongguoAccountError.cancelled
                }
                return HongguoCollectionPage(items: [], hasMore: false, nextOffset: nil)
            }
        }

        await model.loadAccount(.liked)
        let (err1, loading1) = await MainActor.run {
            (model.accountErrors[.liked], model.loadingTabs.contains(.liked))
        }
        XCTAssertNil(err1)
        XCTAssertFalse(loading1)

        await model.loadAccount(.liked)
        let (err2, loading2) = await MainActor.run {
            (model.accountErrors[.liked], model.loadingTabs.contains(.liked))
        }
        XCTAssertNil(err2)
        XCTAssertFalse(loading2)

        await model.loadAccount(.liked)
        let (err3, loading3) = await MainActor.run {
            (model.accountErrors[.liked], model.loadingTabs.contains(.liked))
        }
        XCTAssertNil(err3)
        XCTAssertFalse(loading3)
        XCTAssertEqual(attempts, 3)
    }
}
