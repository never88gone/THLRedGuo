import Combine
import XCTest
@testable import THLRedLookFramework

@MainActor
private final class ListLoadingProvider: DramaSourceProviderProtocol {
    typealias Page = (items: [Drama], hasMore: Bool, page: Int)
    var categoriesPending: CheckedContinuation<[CatalogCategory], Error>?
    var pagePending: CheckedContinuation<Page, Error>?
    var holdCategories = false
    var holdPage = false
    var failCategories = false
    var requests: [Int] = []
    var customCatalog: Page?
    let categories = [CatalogCategory(id: "app:discover:all", name: "全部")]

    func loadCategories(source: String) async throws -> [CatalogCategory] {
        if holdCategories { return try await withCheckedThrowingContinuation { categoriesPending = $0 } }
        if failCategories { throw SourceAPIError.sourceUnavailable("合成分类失败") }
        return categories
    }
    func loadCatalog(source: String, category: String, page: Int, query: String, force: Bool) async throws -> Page {
        requests.append(page)
        if holdPage && page == 2 { return try await withCheckedThrowingContinuation { pagePending = $0 } }
        return response(page)
    }
    func response(_ page: Int) -> Page {
        if let customCatalog { return customCatalog }
        return ([Drama(id: "hongguo:synthetic-\(page)", source: "hongguo", title: "合成短剧\(page)")], page < 3, page)
    }
    func loadSuggestions(query: String) async throws -> [String] { [] }
    func loadDetail(drama: Drama) async throws -> DramaDetail { throw SourceAPIError.coreUninitialized }
    func loadRankingBoards() async throws -> [RankingBoard] { [] }
    func loadRankings(board: String, page: Int) async throws -> [Drama] { [] }
    func loadRecommendations(category: String) async throws -> [Drama] { [] }
}

@MainActor
final class ListLoadingTests: XCTestCase {
    private func eventually(_ condition: () -> Bool) async {
        for _ in 0..<200 {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertTrue(condition())
    }

    private func store() -> LocalStore {
        let name = "THLRedLook.QA.ListLoading." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return LocalStore(defaults: defaults)
    }

    func testAccountCollectionsKeepCursorRowsAndRetryRefresh() async {
        let model = LibraryViewModel(store: store())
        model.isAccountAvailable = { true }
        var requests: [Int] = [], failPage = true, failRefresh = false
        model.followingRequest = { offset, _ in
            requests.append(offset)
            if (offset > 0 && failPage) || (offset == 0 && failRefresh) {
                failPage = false; failRefresh = false; throw HongguoAccountError.network
            }
            return HongguoCollectionPage(items: offset == 0 ? [Anchor(id: "1", name: "甲"), Anchor(id: "2", name: "乙")] : [Anchor(id: "2", name: "乙"), Anchor(id: "3", name: "丙")], hasMore: offset == 0, nextOffset: offset == 0 ? 37 : 40)
        }
        await model.loadAccount(.anchors)
        await model.loadAccount(.anchors, more: true)
        XCTAssertEqual(model.officialAnchors.map(\.id), ["1", "2"])
        XCTAssertNotNil(model.accountErrors[.anchors])
        await model.loadAccount(.anchors, more: true)
        XCTAssertEqual(model.officialAnchors.map(\.id), ["1", "2", "3"])
        XCTAssertEqual(requests, [0, 37, 37])
        failRefresh = true
        await model.loadAccount(.anchors, refresh: true)
        XCTAssertEqual(model.officialAnchors.count, 3)
        await model.loadAccount(.anchors)
        XCTAssertEqual(requests.suffix(2), [0, 0])
        XCTAssertEqual(model.officialAnchors.count, 2)
    }

    func testAccountCollectionRejectsStaleOwnerAndStalledCursor() async {
        let model = LibraryViewModel(store: store())
        model.isAccountAvailable = { true }
        var owner: UInt64 = 1
        model.ownerRevision = { owner }
        var pending: CheckedContinuation<HongguoCollectionPage<HongguoLikedVideo>, Error>?
        model.likesRequest = { _ in try await withCheckedThrowingContinuation { pending = $0 } }
        let task = Task { await model.loadAccount(.liked) }
        await eventually { pending != nil }
        owner += 1; model.syncAccountOwner()
        pending?.resume(returning: HongguoCollectionPage(items: [HongguoLikedVideo(row: ["id":"1", "kind":"episode", "seriesId":"123", "title":"旧数据"])!], hasMore: false, nextOffset: nil))
        await task.value
        XCTAssertTrue(model.officialLikes.isEmpty)
        model.likesRequest = { _ in HongguoCollectionPage(items: [], hasMore: true, nextOffset: 0) }
        await model.loadAccount(.liked)
        XCTAssertNotNil(model.accountErrors[.liked])
    }

    func testOfficialAnchorMigrationAndEpisodeListIdentity() throws {
        let old = Data("{\"id\":\"1\",\"name\":\"主播\",\"avatar\":\"\",\"intro\":\"\",\"followerCount\":10,\"worksCount\":1,\"dramas\":[]}".utf8)
        let anchor = try JSONDecoder().decode(Anchor.self, from: old)
        XCTAssertNil(anchor.following)
        let official = try XCTUnwrap(Anchor(official: ["id":"1", "name":"主播"]))
        XCTAssertNil(official.followerCount); XCTAssertNil(official.worksCount)
        let first = try XCTUnwrap(HongguoLikedVideo(row: ["id":"1", "kind":"episode", "seriesId":"123", "title":"剧"]))
        let second = try XCTUnwrap(HongguoLikedVideo(row: ["id":"2", "kind":"episode", "seriesId":"123", "title":"剧"]))
        XCTAssertNotEqual(first.id, second.id); XCTAssertEqual(first.drama?.id, second.drama?.id)
    }

    func testFirstBatchDisplaysWhileCategoryMetadataIsPending() async {
        let provider = ListLoadingProvider()
        provider.holdCategories = true
        let model = HomeViewModel(repository: provider, store: store())
        let reload = Task { await model.reloadAll() }
        await eventually { provider.categoriesPending != nil && !model.items.isEmpty }
        XCTAssertFalse(model.isLoading)
        XCTAssertEqual(provider.requests, [1])
        provider.categoriesPending?.resume(returning: provider.categories)
        await reload.value
        XCTAssertEqual(model.categories, provider.categories)
    }

    func testCategoryFailureDoesNotDiscardFirstBatch() async {
        let provider = ListLoadingProvider()
        provider.failCategories = true
        let model = HomeViewModel(repository: provider, store: store())
        await model.reloadAll()
        XCTAssertEqual(model.items.map(\.id), ["hongguo:synthetic-1"])
        XCTAssertFalse(model.isLoading)
        XCTAssertNil(model.errorMessage)
        XCTAssertFalse(model.categories.isEmpty)
    }

    func testAutomaticAndRemotePagingShareOneRequest() async {
        let provider = ListLoadingProvider()
        let model = HomeViewModel(repository: provider, store: store())
        await model.reloadAll()
        provider.holdPage = true
        let first = Task { await model.loadNextPage() }
        await eventually { provider.pagePending != nil }
        await model.loadNextPage()
        XCTAssertEqual(provider.requests, [1, 2])
        provider.pagePending?.resume(returning: provider.response(2))
        await first.value
        XCTAssertEqual(model.items.map(\.id), ["hongguo:synthetic-1", "hongguo:synthetic-2"])
        XCTAssertFalse(model.isLoadingMore)
    }

    func testSmallFeedFirstBatchDisplaysWhileNextPageIsPending() async {
        var pending: CheckedContinuation<VideoFeedPage, Never>?
        var requested: [Int] = []
        let model = VideoFeedViewModel(preloadEnabled: false) { page, _ in
            requested.append(page)
            if page == 1 {
                return VideoFeedPage(items: [VideoFeedItem(drama: Drama(id: "first", title: "合成推荐"), episode: 1, position: 0)], page: 1, hasMore: true)
            }
            return await withCheckedContinuation { pending = $0 }
        }
        await model.start()
        XCTAssertEqual(model.current?.id, "first")
        await eventually { pending != nil }
        XCTAssertEqual(requested, [1, 2])
        XCTAssertEqual(model.items.count, 1)
        pending?.resume(returning: VideoFeedPage(items: [VideoFeedItem(drama: Drama(id: "second", title: "合成推荐二"), episode: 1, position: 0)], page: 2, hasMore: false))
        await eventually { !model.isLoading }
        await model.next()
        XCTAssertEqual(model.current?.id, "second")
    }
    func testFeedInitialFailureAndExpiredCursorCanRetry() async {
        for code in ["NETWORK", "CURSOR_EXPIRED"] {
            var attempts = 0
            let model = VideoFeedViewModel(preloadEnabled: false) { page, _ in
                attempts += 1
                if attempts == 1 { throw NSError(domain: "fixture", code: 1, userInfo: ["sourceErrorCode": code]) }
                return VideoFeedPage(items: [VideoFeedItem(drama: Drama(id: "recovered", title: "合成恢复"), episode: 1, position: 0)], page: 1, hasMore: false)
            }
            await model.start()
            XCTAssertNotNil(model.errorMessage)
            await model.retry()
            XCTAssertNil(model.errorMessage)
            XCTAssertEqual(model.current?.id, "recovered")
            XCTAssertEqual(attempts, 2)
        }
    }

    func testCategoryMetadataNormalizationDoesNotDiscardPendingPage() async {
        let provider = ListLoadingProvider()
        provider.holdCategories = true
        let model = HomeViewModel(repository: provider, store: store())
        let reload = Task { await model.reloadAll() }
        await eventually { provider.categoriesPending != nil && !model.items.isEmpty }
        provider.holdPage = true
        let more = Task { await model.loadNextPage() }
        await eventually { provider.pagePending != nil }
        provider.categoriesPending?.resume(returning: provider.categories)
        await reload.value
        XCTAssertEqual(model.selectedCategory.id, "app:discover:all")
        provider.pagePending?.resume(returning: provider.response(2))
        await more.value
        XCTAssertEqual(model.items.count, 2)
        XCTAssertFalse(model.isLoadingMore)
    }

    func testUnpreparedFeedDramaDoesNotReusePreviousEpisodeList() async {
        let old = Drama(id: "test_feed_old", title: "合成旧推荐")
        let next = Drama(id: "test_feed_next", title: "合成新推荐")
        let model = PlayerViewModel(drama: old, allEpisodes: [Episode(id: "old-episode", title: "旧分集", number: 1)], store: store())
        await model.switchFeedDrama(drama: next)
        XCTAssertEqual(model.drama.id, next.id)
        XCTAssertTrue(model.allEpisodes.isEmpty)
        model.onDisappear()
    }

    func testRepeatedSourcePublicationDoesNotRestartCatalogCursor() async {
        let provider = ListLoadingProvider()
        let storage = store()
        let model = HomeViewModel(repository: provider, store: storage)
        await model.reloadAll()
        storage.currentSourceId = "hongguo"
        await Task.yield()
        await Task.yield()
        XCTAssertEqual(provider.requests, [1])
        await model.loadNextPage()
        XCTAssertEqual(provider.requests, [1, 2])
    }

    func testSelectCategoryClearsItemsAndShowsLoading() async {
        let provider = ListLoadingProvider()
        let storage = store()
        let model = HomeViewModel(repository: provider, store: storage)
        await model.reloadAll()
        XCTAssertFalse(model.items.isEmpty)
        XCTAssertFalse(model.isLoading)

        let newCategory = CatalogCategory(id: "app:discover:motion_comic", name: "漫剧")
        model.selectCategory(newCategory, immediate: true)

        XCTAssertTrue(model.items.isEmpty, "切换分类后必须立即清空旧列表，以便视图呈现加载进度条")
        XCTAssertTrue(model.isLoading, "切换分类后必须立即置为 isLoading")
        XCTAssertEqual(model.selectedCategory.id, newCategory.id)

        await eventually { !model.isLoading && !model.items.isEmpty }
        XCTAssertEqual(model.selectedCategory.id, newCategory.id)
        XCTAssertFalse(model.isLoading)
        XCTAssertFalse(model.items.isEmpty)
    }

    func testHomeCatalogPassesThroughDramasFromSource() async {
        let provider = ListLoadingProvider()
        let drama1 = Drama(id: "hongguo:f1", source: "hongguo", title: "短剧一", releaseStatus: "全80集")
        let drama2 = Drama(id: "hongguo:o1", source: "hongguo", title: "短剧二", releaseStatus: "更新至10集")
        provider.customCatalog = ([drama1, drama2], false, 1)

        let storage = store()
        let model = HomeViewModel(repository: provider, store: storage)
        await model.reloadAll()
        XCTAssertEqual(model.items.count, 2)
        XCTAssertEqual(model.items.map(\.id), ["hongguo:f1", "hongguo:o1"])
    }

    func testSubscribeItemAndDramaMergePreserveContentAndItemType() {
        let upcoming = Drama(
            id: "hongguo:7712340773387111448",
            source: "hongguo",
            sourceId: "7712340773387111448",
            title: "待上线预约透传测试",
            cover: "",
            episodes: 0,
            onlineDate: "即将上线",
            releaseStatus: "upcoming",
            contentType: 1007,
            itemType: 14
        )
        let detail = Drama(
            id: "hongguo:7712340773387111448",
            source: "hongguo",
            sourceId: "7712340773387111448",
            title: "待上线预约透传测试",
            cover: "",
            episodes: 0,
            onlineDate: "即将上线",
            releaseStatus: "upcoming"
        )
        let merged = upcoming.merge(with: detail)
        XCTAssertEqual(merged.contentType, 1007)
        XCTAssertEqual(merged.itemType, 14)

        let item = HongguoSubscribeItem(row: [
            "id": "7712340773387111448",
            "title": "待上线预约透传测试",
            "isOnline": false,
            "subscribed": true,
            "contentType": 1007,
            "itemType": 14
        ])
        XCTAssertEqual(item?.drama.contentType, 1007)
        XCTAssertEqual(item?.drama.itemType, 14)
    }

    func testUnifiedExternalSourceContractAcrossBridge() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("thl_unified_source_\(UUID().uuidString)")
        let bridge = NativeBridge(baseDirectory: dir, persistentDeviceSession: false)
        defer { try? FileManager.default.removeItem(at: dir) }

        let script = """
        const meta = { id: "syn_std", name: "统一契约源", version: "1.0.0", features: ["search", "categories"] };
        var spider = {
          meta: meta,
          home: function() { return { class: [{ type_id: "c1", type_name: "主分类" }] }; },
          category: function(tid, pg) { return { list: [{ vod_id: "301", vod_name: typeof html === "undefined" ? "无HTML垫片" : "残留HTML垫片", vod_pic: "", vod_remarks: "2集" }], page: pg, pagecount: pg, hasMore: true }; },
          search: function(kw, q, pg) { return { list: [{ vod_id: "302", vod_name: kw, vod_pic: "", vod_remarks: "1集" }], page: pg, pagecount: pg, hasMore: true }; },
          detail: function(id) { return { list: [{ vod_id: id, vod_name: id, vod_play_from: "一线$$$二线", vod_play_url: "第1集$first_1#第2集$first_2$$$第1集$second_1" }] }; }
        };
        """
        _ = try await bridge.request(action: "jsSource.saveAndLoad", payload: [
            "script": script,
            "fileName": "syn_std.js",
            "autoSelect": false
        ])

        let cats = try await bridge.request(action: "categories", payload: ["source": "syn_std"])
        let catItems = cats["items"] as? [[String: Any]] ?? []
        XCTAssertEqual(catItems.count, 1)
        XCTAssertEqual(catItems.first?["id"] as? String, "c1")

        let catPage = try await bridge.request(action: "catalog", payload: ["source": "syn_std", "category": "c1", "page": 1])
        XCTAssertEqual(catPage["hasMore"] as? Bool, true)
        let firstCatDrama = (catPage["items"] as? [[String: Any]])?.first
        XCTAssertEqual(firstCatDrama?["title"] as? String, "无HTML垫片")

        let searchPage = try await bridge.request(action: "catalog", payload: ["source": "syn_std", "query": "测试", "page": 1])
        XCTAssertEqual(searchPage["hasMore"] as? Bool, true)

        let detailResp = try await bridge.request(action: "detail", payload: [
            "source": "syn_std",
            "drama": ["id": "syn_std:301", "source": "syn_std", "title": "测试"]
        ])
        let freshDrama = detailResp["drama"] as? [String: Any]
        XCTAssertEqual(freshDrama?["title"] as? String, "301")
        let chapters = detailResp["chapters"] as? [[String: Any]] ?? []
        XCTAssertEqual(chapters.count, 2)
        XCTAssertEqual(chapters.first?["url"] as? String, "first_1")
    }

    func testCatalogLoadingViewStoresCategoryName() {
        let view = TVCatalogLoadingView(categoryName: "漫剧")
        XCTAssertEqual(view.categoryName, "漫剧")
        XCTAssertEqual(view.displayMessage, "正在载入【漫剧】短剧...")
        XCTAssertEqual(view.loadingIdentifier, "catalog.loading")

        let rankingView = TVCatalogLoadingView(
            categoryName: "热播榜",
            message: "正在载入【热播榜】榜单...",
            accessibilityIdentifier: "ranking.loading"
        )
        XCTAssertEqual(rankingView.displayMessage, "正在载入【热播榜】榜单...")
        XCTAssertEqual(rankingView.loadingIdentifier, "ranking.loading")

        XCTAssertEqual(TVCatalogLoadingView.litAmount(forIndex: 0, cycleProgress: 0.0), 0.0, accuracy: 0.001)
        XCTAssertEqual(TVCatalogLoadingView.litAmount(forIndex: 0, cycleProgress: 0.25), 1.0, accuracy: 0.001)
        XCTAssertEqual(TVCatalogLoadingView.litAmount(forIndex: 3, cycleProgress: 0.25), 0.0, accuracy: 0.001)
        XCTAssertEqual(TVCatalogLoadingView.litAmount(forIndex: 3, cycleProgress: 0.72), 1.0, accuracy: 0.001)
        XCTAssertEqual(TVCatalogLoadingView.litAmount(forIndex: 0, cycleProgress: 1.0), 0.0, accuracy: 0.001)

        let searchView = TVCatalogLoadingView(
            categoryName: "搜索",
            message: "正在搜索中...",
            accessibilityIdentifier: "search.loading"
        )
        XCTAssertEqual(searchView.displayMessage, "正在搜索中...")
        XCTAssertEqual(searchView.loadingIdentifier, "search.loading")
    }

    func testDiscoveryGridHelperAndDebouncedSelectionCoordinator() async {
        let dramas = (0..<8).map { Drama(id: "d\($0)", title: "剧\($0)") }
        XCTAssertEqual(
            TVDiscoveryGridHelper.resolvePendingNextRow(
                after: "d1",
                focusedDramaId: "d1",
                items: dramas,
                columnsCount: 6,
                hasMore: true,
                errorMessage: nil
            ),
            .focusDrama("d7")
        )
        XCTAssertEqual(
            TVDiscoveryGridHelper.resolvePendingNextRow(
                after: "d7",
                focusedDramaId: "d7",
                items: dramas,
                columnsCount: 6,
                hasMore: true,
                errorMessage: nil
            ),
            .waitForMore
        )
        XCTAssertEqual(
            TVDiscoveryGridHelper.resolvePendingNextRow(
                after: "d7",
                focusedDramaId: "d7",
                items: dramas,
                columnsCount: 6,
                hasMore: false,
                errorMessage: nil
            ),
            .clearPending
        )

        let coordinator = TVDebouncedSelectionCoordinator()
        var triggered: [String] = []
        coordinator.schedule(delayNanoseconds: 60_000_000) { triggered.append("first") }
        coordinator.schedule(delayNanoseconds: 40_000_000) { triggered.append("second") }
        try? await Task.sleep(nanoseconds: 120_000_000)
        XCTAssertEqual(triggered, ["second"])
        coordinator.schedule(delayNanoseconds: 60_000_000) { triggered.append("cancelled") }
        coordinator.cancel()
        try? await Task.sleep(nanoseconds: 90_000_000)
        XCTAssertEqual(triggered, ["second"])
    }

    func testSearchViewModelClearSearchCancelsPendingRequestAndResetsLoading() async throws {
        final class DelayedSearchStubProtocol: URLProtocol {
            override class func canInit(with request: URLRequest) -> Bool { true }
            override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
            override func stopLoading() {}
            override func startLoading() {
                let url = request.url!
                if url.path.contains("device_register") {
                    let body = Data(#"{"device_id_str":"7345678901234567199","install_id_str":"7345678901234567299"}"#.utf8)
                    client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
                    client?.urlProtocol(self, didLoad: body)
                    client?.urlProtocolDidFinishLoading(self)
                    return
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.15) { [weak self] in
                    guard let self else { return }
                    let body = (try? JSONSerialization.data(withJSONObject: [
                        "code": 0,
                        "search_tabs": [[
                            "tab_type": 29,
                            "title": "剧集",
                            "has_more": false,
                            "next_offset": 0,
                            "data": [["video_data": [["series_id": "7345678901234567999", "title": "迟到结果不应写入", "episode_cnt": 10]]]]
                        ]]
                    ])) ?? Data()
                    self.client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
                    self.client?.urlProtocol(self, didLoad: body)
                    self.client?.urlProtocolDidFinishLoading(self)
                }
            }
        }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [DelayedSearchStubProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let suiteName = "THLRedLook.QA.SearchCancel." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(#"{"device_id":"7345678901234567199","iid":"7345678901234567299"}"#, forKey: "thl_tv_hongguo_device_session")
        defaults.set("hongguo", forKey: "zgj_tv_current_source")

        let bridge = NativeBridge(baseDirectory: root, httpSession: session, persistentDeviceSession: true, deviceDefaults: defaults, accountSnapshot: { (nil, 0) })
        let repo = NativeRepository(bridge: bridge, playbackBridge: bridge)
        let store = LocalStore(defaults: defaults)
        await JSSourceService.shared.initialize()

        let vm = SearchViewModel(repository: repo, store: store)
        let searchTask = Task { await vm.executeSearch(keyword: "延迟词") }
        try await Task.sleep(nanoseconds: 30_000_000)
        XCTAssertTrue(vm.isLoading)

        vm.clearSearch()
        XCTAssertFalse(vm.isLoading)
        XCTAssertFalse(vm.hasSearched)
        XCTAssertTrue(vm.searchResults.isEmpty)

        await searchTask.value
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertFalse(vm.isLoading)
        XCTAssertFalse(vm.hasSearched)
        XCTAssertTrue(vm.searchResults.isEmpty)
    }

    func testFeedLoadingViewIdentityAndDisplayMessage() {
        let feedView = TVCatalogLoadingView(
            categoryName: "推荐",
            message: "正在准备推荐短视频…",
            accessibilityIdentifier: "feed.loading"
        )
        XCTAssertEqual(feedView.displayMessage, "正在准备推荐短视频…")
        XCTAssertEqual(feedView.loadingIdentifier, "feed.loading")
    }

    func testLocalStoreDeduplicatesSmallWatchProgressUpdatesAndPersistsForceOrLargeDelta() throws {
        let suiteName = "THLRedLook.QA.WatchDedup." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var uploadCount = 0
        let store = LocalStore(defaults: defaults, cloudUpload: { _ in uploadCount += 1 })
        let drama = Drama(id: "synthetic:watch_dedup", source: "synthetic", title: "防抖进度剧集")

        store.recordWatch(drama: drama, episode: 1, position: 10.0, duration: 120.0)
        XCTAssertEqual(uploadCount, 1)
        XCTAssertEqual(store.getWatchEntry(dramaId: drama.id)?.position, 10.0)

        // 同集且变化小于 2 秒、非 force 时跳过重复编码落盘与上传
        store.recordWatch(drama: drama, episode: 1, position: 11.2, duration: 120.0, force: false)
        XCTAssertEqual(uploadCount, 1)
        XCTAssertEqual(LocalStore(defaults: defaults, cloudUpload: { _ in }).getWatchEntry(dramaId: drama.id)?.position, 10.0)

        // 变化 >= 2 秒或传入 force=true 时立即落盘
        store.recordWatch(drama: drama, episode: 1, position: 15.0, duration: 120.0, force: false)
        XCTAssertEqual(uploadCount, 2)
        store.recordWatch(drama: drama, episode: 1, position: 15.5, duration: 120.0, force: true)
        XCTAssertEqual(uploadCount, 3)
        XCTAssertEqual(LocalStore(defaults: defaults, cloudUpload: { _ in }).getWatchEntry(dramaId: drama.id)?.position, 15.5)
    }

    func testSourceDiagnosticsBatchesRepeatedEntryObjectWillChangeNotifications() async {
        let diagnostics = SourceDiagnostics()
        var notifyCount = 0
        let cancellable = diagnostics.objectWillChange.sink { _ in
            notifyCount += 1
        }
        defer { cancellable.cancel() }

        for i in 0..<10 {
            diagnostics.add(
                SourceDiagnosticEntry(
                    context: "测试",
                    stage: "搜索",
                    url: "https://example.com/\(i)",
                    status: 200
                )
            )
        }
        XCTAssertEqual(diagnostics.entries.count, 10)
        XCTAssertEqual(notifyCount, 0)

        try? await Task.sleep(nanoseconds: 250_000_000)
        XCTAssertEqual(notifyCount, 1)
        XCTAssertFalse(SourceDiagnostics.sourceManifest.isEmpty || SourceDiagnostics.sourceBundleStatus.isEmpty)
    }
}
