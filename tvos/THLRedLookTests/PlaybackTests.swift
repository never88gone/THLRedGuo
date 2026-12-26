import XCTest
import AVFoundation
import UIKit
import SwiftUI
import JavaScriptCore
@testable import THLRedLookFramework

@MainActor
final class PlaybackTests: XCTestCase {
    private let repository = NativeRepository.shared
    private var videoView: UIView?
    private var videoLayer: AVPlayerLayer?
    private var testStarted = Date()

    func testReTaGanMaDynamicVideoPlayback() async throws {
        await JSSourceService.shared.initialize()
        let query = "惹他干嘛，她家夫君妖力无边！第八季"
        let catalog = try await repository.loadCatalog(source: "hongguo", query: query, force: true)
        let drama = try XCTUnwrap(catalog.items.first { $0.title.contains("惹") && $0.title.contains("第八季") } ?? catalog.items.first)
        let detail = try await repository.loadDetail(drama: drama)
        XCTAssertGreaterThanOrEqual(detail.episodes.count, 1)

        let firstEpisode = try XCTUnwrap(detail.episodes.first)
        let plan1 = try await repository.resolvePlayback(drama: detail.drama, episode: firstEpisode, episodeIndex: 1)
        XCTAssertFalse(plan1.url.isEmpty)
        XCTAssertTrue(plan1.url.hasPrefix("https://"))

        if detail.episodes.count >= 2 {
            let ep2 = detail.episodes[1]
            let plan2 = try await repository.resolvePlayback(drama: detail.drama, episode: ep2, episodeIndex: 2)
            XCTAssertFalse(plan2.url.isEmpty)
            XCTAssertTrue(plan2.url.hasPrefix("https://"))
        }

        if detail.episodes.count >= 10 {
            let ep10 = detail.episodes[9]
            let plan10 = try await repository.resolvePlayback(drama: detail.drama, episode: ep10, episodeIndex: 10)
            XCTAssertFalse(plan10.url.isEmpty)
            XCTAssertTrue(plan10.url.hasPrefix("https://"))
        }

        if ProcessInfo.processInfo.environment["HONGGUO_LIVE"] == "1" {
            let playerModel = try model(detail)
            defer { playerModel.onDisappear() }
            await playerModel.preparePlayback(episodeIndex: 1)
            try await ready(playerModel)
            XCTAssertGreaterThan(playerModel.currentTime, 0.5)
            XCTAssertNil(playerModel.errorMessage)
        }
    }

    func testBatchVideoDiagnostics() throws {
        let detail = try XCTUnwrap(URL(string: "https://reading.snssdk.com/novel/player/multi_video_detail/v1/"))
        let directory = try XCTUnwrap(URL(string: "https://reading.snssdk.com/reading/bookapi/directory/all_items/v"))
        let multiDetail = try XCTUnwrap(URL(string: "https://reading.snssdk.com/reading/bookapi/multi-detail/v1/"))
        let playback = try XCTUnwrap(URL(string: "https://reading.snssdk.com/reading/bookapi/video_tab/multi_video_model/v"))
        XCTAssertEqual(SourceDiagnostics.stage(for: detail), "详情")
        XCTAssertEqual(SourceDiagnostics.stage(for: directory), "详情")
        XCTAssertEqual(SourceDiagnostics.stage(for: multiDetail), "详情")
        XCTAssertEqual(SourceDiagnostics.stage(for: playback), "播放解析")
    }

    func testOfficialAccountCookieScope() throws {
        let now = Date()
        let record = HongguoAccountRecord(id: "123", nickname: "synthetic", cookies: [
            HongguoCookie(name: "sessionid", value: "synthetic-session", domain: "hongguoduanju.com", path: "/", expires: now.addingTimeInterval(60)),
            HongguoCookie(name: "passport_csrf_token", value: "synthetic-csrf", domain: "hongguoduanju.com", path: "/", expires: nil),
            HongguoCookie(name: "uid_tt", value: "expired", domain: "hongguoduanju.com", path: "/", expires: now.addingTimeInterval(-60))])
        let vault = HongguoAccountVault.shared
        XCTAssertEqual(vault.header(for: try XCTUnwrap(URL(string: "https://reading.snssdk.com/novel/player/multi_video_model/v1/")), record: record), "sessionid=synthetic-session")
        XCTAssertEqual(vault.header(for: try XCTUnwrap(URL(string: "https://api5-normal.fqnovel.com/novel/player/multi_video_model/v1/")), record: record), "sessionid=synthetic-session")
        for raw in ["https://v5-reading-video.qznovelvod.com/reading/test", "https://github.com/reading/test", "https://reading.snssdk.com.evil.test/reading/test", "http://reading.snssdk.com/reading/test", "https://reading.snssdk.com/unrelated", "https://api5-normal.fqnovel.com.evil.test/novel/player/multi_video_model/v1/", "https://api5-normal.fqnovel.com/unrelated"] {
            XCTAssertEqual(vault.header(for: try XCTUnwrap(URL(string: raw)), record: record), "")
        }
    }

    func testOfficialAccountSourceContracts() async throws {
        let command = try await NativeBridge.shared.accountRequest("qr")
        let url = try XCTUnwrap(URLComponents(string: try XCTUnwrap(command["url"] as? String)))
        XCTAssertEqual(url.host, "hongguoduanju.com")
        XCTAssertEqual(url.path, "/passport/web/get_qrcode/")
        XCTAssertEqual(url.queryItems?.first { $0.name == "aid" }?.value, "513755")
        let profile = try await NativeBridge.shared.accountParse("profile", body: "{\"code\":0,\"data\":{\"biz_user_id\":7688558312157088793,\"user_name\":\"synthetic\"}}")
        XCTAssertEqual(profile["id"] as? String, "7688558312157088793")
        do {
            _ = try await NativeBridge.shared.accountParse("poll", body: "{\"message\":\"error\",\"data\":{\"error_code\":1102,\"description\":\"synthetic\"}}")
            XCTFail("Business rejection must remain distinguishable from a network failure")
        } catch { XCTAssertEqual(error as? HongguoAccountError, .business(1102)) }
    }

    func testOfficialAccountLibraryContracts() async throws {
        let rows = try await NativeBridge.shared.accountParse("history", body: "{\"code\":0,\"data\":null,\"video_data\":[{\"series_id\":7688558312157088793,\"vid\":1234567890123456789,\"vid_index\":12,\"current_play_time\":23500,\"current_total_time\":90000}]}")
        let items = try XCTUnwrap(rows["items"] as? [[String: Any]])
        XCTAssertEqual(items.first?["id"] as? String, "7688558312157088793")
        XCTAssertEqual((items.first?["episode"] as? NSNumber)?.intValue, 12)
        XCTAssertEqual((items.first?["positionMs"] as? NSNumber)?.intValue, 23500)
        let favorites = try await NativeBridge.shared.accountParse("favorites", body: "{\"code\":0,\"data\":{\"video_shelf_info\":[{\"series_id\":7688558312157088793,\"book_type\":2,\"collect_time\":1700000000}]}}")
        XCTAssertEqual((favorites["items"] as? [[String: Any]])?.first?["id"] as? String, "7688558312157088793")
        do {
            _ = try await NativeBridge.shared.accountParse("favorites", body: "{\"code\":0,\"data\":null}")
            XCTFail("Invalid library data must remain an error")
        } catch { XCTAssertEqual(error as? HongguoAccountError, .invalid) }
    }

    func testOfficialAccountProfileRequestUsesBoundDevice() async throws {
        try XCTSkipIf(HongguoAccountVault.shared.snapshot.record != nil, "Requires an isolated guest fixture")
        let suite = "THLRedLook.AccountContract." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("{\"iid\":\"7345678901234567200\",\"device_id\":\"7345678901234567100\",\"cdid\":\"synthetic-device\"}", forKey: "thl_tv_hongguo_device_session")
        let bridge = NativeBridge(deviceDefaults: defaults)
        let command = try await bridge.accountRequest("profile")
        let url = try XCTUnwrap(URLComponents(string: try XCTUnwrap(command["url"] as? String)))
        XCTAssertEqual(url.host, "api5-normal-sinfonlinea.fqnovel.com")
        XCTAssertEqual(url.path, "/reading/user/info/v1/")
        XCTAssertEqual(url.queryItems?.first { $0.name == "device_id" }?.value, "7345678901234567100")
        XCTAssertNotNil((command["headers"] as? [String: String])?["x-medusa"])
    }

    override func setUp() {
        super.setUp()
        testStarted = Date()
    }

    override func tearDown() {
        if ProcessInfo.processInfo.environment["HONGGUO_LIVE"] == "1" {
            let traces = SourceDiagnostics.shared.entries.filter { $0.at >= testStarted }.map { entry -> [String: Any] in
                var trace: [String: Any] = ["at": entry.at.timeIntervalSince1970, "context": entry.context, "stage": entry.stage,
                 "host": entry.host, "path": URL(string: entry.url)?.path ?? "", "status": entry.status,
                 "code": entry.errorCode, "bodyBytes": entry.bodyBytes ?? -1, "elapsedMs": entry.elapsedMs,
                 "session": entry.sessionStatus]
                if let hasMedusa = entry.hasMedusa {
                    trace["hasMedusa"] = hasMedusa
                    trace["businessCode"] = entry.businessCode
                    trace["declaredBodyBytes"] = entry.declaredBodyBytes
                }
                return trace
            }
            if let bytes = try? JSONSerialization.data(withJSONObject: traces, options: [.sortedKeys]) {
                let text = String(decoding: bytes, as: UTF8.self)
                print("THL_LIVE_TRACES " + text)
                let attachment = XCTAttachment(string: text)
                attachment.name = "playback-traces.json"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        }
        videoLayer?.player = nil
        videoLayer?.removeFromSuperlayer()
        videoView?.removeFromSuperview()
        videoLayer = nil
        videoView = nil
        super.tearDown()
    }

    private func live() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HONGGUO_LIVE"] == "1")
        XCTAssertEqual(ProcessInfo.processInfo.environment["DISABLE_REMOTE_IMAGES"], "1")
    }

    private func wait(seconds: Double = 150, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition() && Date() < deadline { try await Task.sleep(nanoseconds: 100_000_000) }
        XCTAssertTrue(condition(), "Timed out waiting for native playback")
        guard condition() else { throw NSError(domain: "PlaybackTests", code: 1) }
    }

    private func attach(_ player: AVPlayer) throws {
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow }
        let view = UIView(frame: CGRect(x: 100, y: 100, width: 640, height: 360))
        let layer = AVPlayerLayer(player: player)
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        try XCTUnwrap(window).addSubview(view)
        videoLayer?.removeFromSuperlayer()
        videoView?.removeFromSuperview()
        videoLayer = layer
        videoView = view
    }

    private func ready(_ model: PlayerViewModel) async throws {
        try await wait { model.errorMessage != nil || (model.player != nil && !model.isLoading && model.duration > 1 && model.currentTime > 0.5) }
        if let error = model.errorMessage {
            XCTFail(error)
            throw NSError(domain: "PlaybackTests", code: 2, userInfo: [NSLocalizedDescriptionKey: error])
        }
        let player = try XCTUnwrap(model.player)
        try attach(player)
        try await wait(seconds: 20) { self.videoLayer?.isReadyForDisplay == true }
        let item = try XCTUnwrap(player.currentItem)
        let video = try await item.asset.loadTracks(withMediaType: .video)
        let audio = try await item.asset.loadTracks(withMediaType: .audio)
        XCTAssertFalse(video.isEmpty)
        XCTAssertFalse(audio.isEmpty)
        XCTAssertNil(model.errorMessage)
    }

    private func detail(_ id: String) async throws -> DramaDetail {
        try await repository.loadDetail(drama: Drama(id: "hongguo:" + id, source: "hongguo", sourceId: id, title: "原生播放验证"))
    }

    private func model(_ detail: DramaDetail) throws -> PlayerViewModel {
        let suite = "THLRedLook.PlaybackFixture." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let result = PlayerViewModel(drama: detail.drama, allEpisodes: detail.episodes, repository: repository,
                                     store: LocalStore(defaults: defaults, cloudUpload: { _ in }))
        result.danmakuEnabled = false
        return result
    }

    func testLiveDanmakuWindowsAndPlaybackClock() async throws {
        try live()
        await JSSourceService.shared.initialize()
        let data = try await detail("7694896136963755032")
        let model = PlayerViewModel(drama: data.drama, allEpisodes: data.episodes, repository: repository)
        model.danmakuEnabled = true
        defer { model.onDisappear() }
        await model.preparePlayback(episodeIndex: 1)
        try await ready(model)
        let plan = try XCTUnwrap(model.plan)
        XCTAssertTrue(plan.danmakuId.hasPrefix("hongguo:7694896136963755032:"))
        var seen = Set<String>()
        for start in [Int64(0), 30000, 60000] {
            let items = try await repository.loadDanmaku(plan: plan, startMs: start, durationMs: 120000)
            XCTAssertFalse(items.isEmpty)
            for item in items {
                XCTAssertGreaterThanOrEqual(item.timeMs, start)
                XCTAssertLessThan(item.timeMs, start + 30000)
                XCTAssertTrue(seen.insert(item.id).inserted)
            }
            print("THL_TV_DANMAKU startMs=\(start) count=\(items.count) exactEpisode=true")
        }
        model.seekBy(seconds: 36 - model.currentTime)
        try await wait(seconds: 20) { model.activeDanmakus.contains { $0.timeMs >= 30000 } }
        XCTAssertTrue(model.activeDanmakus.allSatisfy { Double($0.timeMs) <= model.currentTime * 1000 })
        model.togglePlayPause()
        let paused = model.currentTime
        try await Task.sleep(nanoseconds: 1_100_000_000)
        XCTAssertEqual(model.currentTime, paused, accuracy: 0.15)
        model.toggleDanmaku()
        XCTAssertTrue(model.activeDanmakus.isEmpty)
        model.toggleDanmaku()
        try await wait(seconds: 20) { !model.activeDanmakus.isEmpty }
        model.onDisappear()
        XCTAssertTrue(model.activeDanmakus.isEmpty)
        print("THL_TV_DANMAKU_CLOCK seek=true pause=true toggle=true exit=true")
    }

    func testLivePauseQualityInterruptionAndHistory() async throws {
        try live()
        await JSSourceService.shared.initialize()
        let suite = "THLRedLook.QA.Playback." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = LocalStore(defaults: defaults, cloudUpload: { _ in })
        let data = try await detail("7694896136963755032")
        let model = PlayerViewModel(drama: data.drama, allEpisodes: data.episodes, repository: repository, store: store)
        model.danmakuEnabled = false
        defer { model.onDisappear() }
        await model.preparePlayback(episodeIndex: 1)
        try await ready(model)
        model.seekBy(seconds: 20 - model.currentTime)
        try await wait(seconds: 15) { (model.player?.currentTime().seconds ?? 0) >= 19.5 }
        model.togglePlayPause()
        let paused = model.currentTime
        model.setRate(1.5)
        try await Task.sleep(nanoseconds: 700_000_000)
        XCTAssertEqual(model.currentTime, paused, accuracy: 0.2)
        await model.changeQuality(model.selectedQuality == 720 ? 360 : 720)
        try await wait(seconds: 90) { !model.isLoading && model.player?.currentItem?.status == .readyToPlay && model.duration > 0 }
        XCTAssertNil(model.errorMessage)
        XCTAssertFalse(model.isPlaying)
        XCTAssertFalse(model.wantsPlayback)
        XCTAssertFalse(model.isBuffering)
        XCTAssertEqual(try XCTUnwrap(model.player).rate, 0)
        XCTAssertEqual(model.currentTime, paused, accuracy: 0.75)
        model.setSceneActive(false)
        model.setSceneActive(true)
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertFalse(model.isPlaying)
        model.togglePlayPause()
        try await wait(seconds: 15) { model.currentTime > paused + 0.5 && model.isPlaying }
        model.setSceneActive(false)
        let interrupted = model.currentTime
        try await Task.sleep(nanoseconds: 1_000_000_000)
        XCTAssertEqual(model.currentTime, interrupted, accuracy: 0.2)
        model.setSceneActive(true)
        try await wait(seconds: 15) { model.isPlaying && model.currentTime > interrupted + 0.5 }
        model.onDisappear()
        let history = try XCTUnwrap(LocalStore(defaults: defaults, cloudUpload: { _ in }).getWatchEntry(dramaId: data.drama.id))
        XCTAssertEqual(history.episode, 1)
        XCTAssertGreaterThan(history.position, interrupted)
        XCTAssertGreaterThan(history.duration, history.position)
        print("THL_TV_PLAYBACK pauseQuality=true interruption=true resume=true historyPersistence=true")
    }

    func testLiveFinalEpisodeStopsAndReplays() async throws {
        try live()
        await JSSourceService.shared.initialize()
        let suite = "THLRedLook.QA.End." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = LocalStore(defaults: defaults, cloudUpload: { _ in })
        let data = try await detail("7694896136963755032")
        let model = PlayerViewModel(drama: data.drama, allEpisodes: Array(data.episodes.prefix(1)), repository: repository, store: store)
        model.danmakuEnabled = false
        defer { model.onDisappear() }
        await model.preparePlayback(episodeIndex: 1)
        try await ready(model)
        model.seekBy(seconds: model.duration - model.currentTime - 0.2)
        try await wait(seconds: 20) { !model.isPlaying && model.currentTime >= model.duration - 0.5 }
        let player = try XCTUnwrap(model.player)
        try await Task.sleep(nanoseconds: 21_000_000_000)
        model.requestRecovery(reason: "End-of-playlist delayed event")
        XCTAssertTrue(model.player === player)
        XCTAssertFalse(model.isLoading)
        XCTAssertNil(model.errorMessage)
        XCTAssertTrue(try XCTUnwrap(store.getWatchEntry(dramaId: data.drama.id)).finished)
        model.togglePlayPause()
        try await wait(seconds: 20) { model.isPlaying && model.currentTime > 0.5 && model.currentTime < 8 }
        model.onDisappear()
        XCTAssertFalse(try XCTUnwrap(LocalStore(defaults: defaults, cloudUpload: { _ in }).getWatchEntry(dramaId: data.drama.id)).finished)
        print("THL_TV_PLAYBACK finalEpisode=true noFalseRecovery=true replay=true history=true")
    }

    func testLiveSearchPaginationAndNativePlayback() async throws {
        try live()
        await JSSourceService.shared.initialize()
        for query in ["都市", "穿越", "萌宝", "罪案"] {
            let search = SearchViewModel(repository: repository)
            await search.executeSearch(keyword: query)
            XCTAssertNil(search.errorMessage)
            XCTAssertFalse(search.searchResults.isEmpty)
            let firstIDs = Set(search.searchResults.map(\.id))
            if search.hasMore {
                await search.loadMore()
                XCTAssertNil(search.errorMessage)
                XCTAssertGreaterThan(search.searchResults.count, firstIDs.count)
                XCTAssertEqual(Set(search.searchResults.map(\.id)).count, search.searchResults.count)
            }
            let selected = try XCTUnwrap(search.searchResults.first)
            XCTAssertTrue(selected.cover.hasPrefix("https://"))
            let detail = try await repository.loadDetail(drama: selected)
            let model = try model(detail)
            defer { model.onDisappear() }
            let episode = max(1, detail.episodes.count / 2)
            await model.preparePlayback(episodeIndex: episode)
            try await ready(model)
            XCTAssertFalse(try XCTUnwrap(model.plan).decryptionKey.isEmpty)
            let position = model.duration * 0.6
            model.seekBy(seconds: position - model.currentTime)
            try await wait(seconds: 25) { model.currentTime > position + 0.5 }
            print("THL_TV_SEARCH_PLAY query=\(query) series=\(selected.sourceId) episode=\(episode) firstFrame=true audio=true seek=true")
            model.onDisappear()
        }
    }

    func testLiveSourcePublicationKeepsSearchState() async throws {
        try live()
        await JSSourceService.shared.initialize()
        let store = LocalStore()
        store.currentSourceId = "hongguo"
        let search = SearchViewModel(repository: repository, store: store)
        await search.executeSearch(keyword: "都市")
        XCTAssertFalse(search.searchResults.isEmpty)
        let ids = search.searchResults.map(\.id)
        store.currentSourceId = "hongguo"
        XCTAssertTrue(search.hasSearched)
        XCTAssertEqual(search.searchResults.map(\.id), ids)
        let pending = Task { await search.executeSearch(keyword: "穿越") }
        await Task.yield()
        store.currentSourceId = "hongguo"
        await pending.value
        XCTAssertTrue(search.hasSearched)
        XCTAssertFalse(search.searchResults.isEmpty)
        XCTAssertNil(search.errorMessage)
        print("THL_TV_SEARCH_STATE repeatedSource=true pendingSearchRetained=true resultsRetained=true")
    }

    func testLiveModelDiagnosticsAcrossSeries() async throws {
        try live()
        await JSSourceService.shared.initialize()
        let series = ["7694896136963755032", "7688558312157088793", "7698294694886788121"]
        var played = 0
        for (index, id) in series.enumerated() {
            if index > 0 { try await Task.sleep(nanoseconds: 5_000_000_000) }
            let started = Date()
            var stage = "detail"
            do {
                let data: DramaDetail
                do {
                    data = try await detail(id)
                } catch {
                    stage = "resolveAfterDetailFailure"
                    let drama = Drama(id: "hongguo:" + id, source: "hongguo", sourceId: id, title: "原生播放验证")
                    _ = try await repository.resolvePlayback(drama: drama, episodeIndex: 1)
                    stage = "detail"
                    throw error
                }
                let player = try model(data)
                defer { player.onDisappear() }
                stage = "playback"
                await player.preparePlayback(episodeIndex: 1)
                try await ready(player)
                let before = player.currentTime
                try await wait(seconds: 15) { player.currentTime > before + 2 }
                played += 1
                stage = "playing"
            } catch {
                let code = SourceDiagnostics.safeCode((error as NSError).userInfo["diagnosticCode"])
                print("THL_MODEL_ERROR sample=\(index + 1) stage=\(stage) code=\(code)")
            }
            let requests = SourceDiagnostics.shared.entries.filter { $0.at >= started && $0.stage == "播放解析" }
            print("THL_MODEL_CASE sample=\(index + 1) result=\(stage) requests=\(requests.count)")
            XCTAssertTrue(requests.allSatisfy { $0.hasMedusa != nil })
        }
        XCTAssertEqual(played, series.count)
    }

    func testLivePreviouslyFailedEpisodes() async throws {
        try live()
        for (id, number) in [("7691902718872407102", 38), ("7685288902453644313", 41), ("7660929494034680857", 10)] {
            let detail = try await detail(id)
            let model = try model(detail)
            defer { model.onDisappear() }
            await model.preparePlayback(episodeIndex: number)
            try await ready(model)
            let target = model.duration * 0.6
            model.seekBy(seconds: target - model.currentTime)
            try await wait(seconds: 25) { model.currentTime > target + 0.5 }
            print("THL_TV_REGRESSION series=\(id) episode=\(number) firstFrame=true audio=true seek=true")
            let local = (model.player?.currentItem?.asset as? AVURLAsset)?.url
            model.onDisappear()
            if let local, local.isFileURL { XCTAssertFalse(FileManager.default.fileExists(atPath: local.path)) }
        }
    }

    func testLiveLargeEpisodePreparation() async throws {
        try live()
        let detail = try await detail("7674630261790739481")
        let model = try model(detail)
        defer { model.onDisappear() }
        let started = Date()
        await model.preparePlayback(episodeIndex: 9)
        try await ready(model)
        let target = model.duration * 0.6
        model.seekBy(seconds: target - model.currentTime)
        try await wait(seconds: 25) { model.currentTime > target + 0.5 }
        print("THL_TV_LARGE series=7674630261790739481 episode=9 firstFrame=true audio=true seek=true preparationSeconds=\(Int(Date().timeIntervalSince(started)))")
    }

    func testLiveFailureRecoveryAndContinuousPlayback() async throws {
        try live()
        let detail = try await detail("7694896136963755032")
        let model = try model(detail)
        defer { model.onDisappear() }
        await model.preparePlayback(episodeIndex: 37)
        try await ready(model)
        let failedURL = try XCTUnwrap(model.plan).url
        let position = model.currentTime
        let failedItem = AVPlayerItem(url: URL(fileURLWithPath: "/nonexistent-thl-native-test.mp4"))
        model.startPlaybackWithItem(item: failedItem, seekTo: position)
        try await wait { !model.isLoading && model.player?.currentItem?.status == .readyToPlay && model.plan?.url != failedURL && model.currentTime > position + 0.5 }
        try await ready(model)
        print("THL_TV_RECOVERY nativeFailure=true excludedFailedUrl=true resumed=true")
        model.seekBy(seconds: 45 - model.currentTime)
        try await wait(seconds: 10) { model.currentTime > 45.5 }
        model.seekBy(seconds: -30)
        let rewindPlayer = model.player
        let rewindURL = model.plan?.url
        try await Task.sleep(nanoseconds: 21_000_000_000)
        XCTAssertTrue(model.player === rewindPlayer)
        XCTAssertEqual(model.plan?.url, rewindURL)
        XCTAssertFalse(model.isLoading)
        XCTAssertGreaterThan(model.currentTime, 30)
        print("THL_TV_BACKWARD continuous=true noFalseStallRecovery=true")
        model.seekBy(seconds: model.duration - model.currentTime - 1.5)
        try await wait { model.currentEpisodeIndex == 38 && !model.isLoading && model.currentTime > 0.5 }
        try await ready(model)
        await model.previousEpisode()
        try await ready(model)
        XCTAssertEqual(model.currentEpisodeIndex, 37)
        print("THL_TV_TRANSITIONS autoNext=true previous=true")
    }

    func testLiveEightAutomaticEpisodeTransitions() async throws {
        try live()
        await JSSourceService.shared.initialize()
        let data = try await detail("7694896136963755032")
        let suite = "THLRedLook.Automatic." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = PlayerViewModel(drama: data.drama, allEpisodes: data.episodes, repository: repository, store: LocalStore(defaults: defaults, cloudUpload: { _ in }))
        model.danmakuEnabled = false
        defer { model.onDisappear() }
        await model.preparePlayback(episodeIndex: 1)
        for episode in 1...8 {
            try await ready(model)
            XCTAssertEqual(model.currentEpisodeIndex, episode)
            XCTAssertFalse(try XCTUnwrap(model.plan).decryptionKey.isEmpty)
            print("THL_CONTINUOUS episode=\(episode) video=true audio=true position=\(model.currentTime)")
            if episode < 8 {
                model.seekBy(seconds: max(0, model.duration - model.currentTime - 6))
                try await wait(seconds: 100) { model.currentEpisodeIndex == episode + 1 && !model.isLoading && model.currentTime > 0.5 }
            }
        }
        print("THL_CONTINUOUS automaticTransitions=7 lastEpisode=8 error=false")
    }

    func testLiveDebugSourceVideoAudioAndNaturalNext() async throws {
        try live()
        await JSSourceService.shared.initialize()
        let data = try await detail("7695704804978330649")
        let model = try model(data)
        defer { model.onDisappear() }
        let isSignedIn = HongguoAccountVault.shared.snapshot.record?.hasSession == true
        print("THL_DEBUG_TV_SESSION signedIn=\(isSignedIn) contentType=\(data.drama.contentType ?? 0)")
        let savedGuest = UserDefaults.standard.string(forKey: "thl_tv_hongguo_device_session")
        await model.preparePlayback(episodeIndex: 3)
        try await ready(model)
        XCTAssertEqual(model.currentEpisodeIndex, 3)
        XCTAssertEqual(model.selectedQuality, 1080)
        XCTAssertEqual(model.playbackRate, 1)
        XCTAssertFalse(try XCTUnwrap(model.player).isMuted)
        XCTAssertGreaterThan(try XCTUnwrap(model.player).volume, 0)
        let initial = model.currentTime
        try await wait(seconds: 20) { model.currentTime > initial + 3 }
        print("THL_DEBUG_TV_NATIVE episode=3 quality=1080 firstFrame=true audioTrack=true volume=positive natural=true seek=false")
        let deadline = Date().addingTimeInterval(120)
        while model.currentEpisodeIndex == 3 && Date() < deadline {
            XCTAssertNil(model.errorMessage)
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        XCTAssertEqual(model.currentEpisodeIndex, 4)
        try await ready(model)
        let next = model.currentTime
        try await wait(seconds: 20) { model.currentTime > next + 5 }
        XCTAssertEqual(model.selectedQuality, 1080)
        XCTAssertFalse(try XCTUnwrap(model.player).isMuted)
        XCTAssertGreaterThan(try XCTUnwrap(model.player).volume, 0)
        XCTAssertTrue(UserDefaults.standard.string(forKey: "thl_tv_hongguo_device_session") == savedGuest)
        print("THL_DEBUG_TV_NATIVE_RESULT episode=4 quality=1080 firstFrame=true audioTrack=true volume=positive natural=true seek=false guestPreserved=true")
    }

    func testLiveNaturalContinuousPlaybackWithoutSeeking() async throws {
        try live()
        await JSSourceService.shared.initialize()
        let noApk = ProcessInfo.processInfo.environment["THL_NO_APK_PROFILE"] == "1"
        let suite = "THLRedLook.Natural." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let transientRead = ProcessInfo.processInfo.environment["THL_NATURAL_TEMPORARY_PROFILE_READ"] == "1" ? OnceUnavailablePlaybackProfile() : nil
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let playbackSource: NativeRepository
        let preloadingSource: NativeRepository
        if noApk {
            playbackSource = NativeRepository(
                bridge: NativeBridge(baseDirectory: root.appendingPathComponent("data"), playbackProfileLoader: { nil }),
                playbackBridge: NativeBridge(baseDirectory: root.appendingPathComponent("play"), playbackProfileLoader: { nil }))
            preloadingSource = NativeRepository(
                bridge: NativeBridge(baseDirectory: root.appendingPathComponent("preloadData"), playbackProfileLoader: { nil }),
                playbackBridge: NativeBridge(baseDirectory: root.appendingPathComponent("preloadPlay"), playbackProfileLoader: { nil }))
        } else if let transientRead {
            let bridge = NativeBridge(baseDirectory: root, playbackProfileLoader: { try transientRead.load() })
            playbackSource = NativeRepository(bridge: NativeBridge.shared, playbackBridge: bridge)
            preloadingSource = .preloading
        } else {
            playbackSource = repository
            preloadingSource = .preloading
        }
        let data = try await playbackSource.loadDetail(drama: Drama(id: "hongguo:7694896136963755032", source: "hongguo", sourceId: "7694896136963755032", title: "雾锁情迷"))
        let model = PlayerViewModel(drama: data.drama, allEpisodes: data.episodes, repository: playbackSource, preloadingRepository: preloadingSource, store: LocalStore(defaults: defaults, cloudUpload: { _ in }))
        model.danmakuEnabled = !noApk
        defer { model.onDisappear() }
        let firstEpisode = Int(ProcessInfo.processInfo.environment["THL_NATURAL_FIRST_EPISODE"] ?? "") ?? 5
        let completeEpisodes = Int(ProcessInfo.processInfo.environment["THL_NATURAL_COMPLETE_EPISODES"] ?? "") ?? 3
        let finalEpisode = firstEpisode + completeEpisodes
        guard firstEpisode > 0, completeEpisodes > 0, finalEpisode <= data.episodes.count else {
            XCTFail("Natural playback range is outside the selected drama")
            return
        }
        let savedGuest = UserDefaults.standard.string(forKey: "thl_tv_hongguo_device_session")
        let began = Date()
        var events: [[String: Any]] = []
        func record(_ event: [String: Any]) {
            var value = event
            value["elapsedSeconds"] = Int(Date().timeIntervalSince(began))
            events.append(value)
            if let bytes = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]), let text = String(data: bytes, encoding: .utf8) {
                print("THL_NATURAL " + text)
            }
        }
        record(["stage": "selected", "title": data.drama.title, "seriesId": data.drama.cleanSourceId, "rate": 1, "seek": false, "firstEpisode": firstEpisode, "completeEpisodes": completeEpisodes])
        await model.preparePlayback(episodeIndex: firstEpisode)
        if transientRead != nil {
            XCTAssertNil(model.errorMessage)
            record(["stage": "optionalSigningCacheUnavailable", "playbackAllowed": true])
        }
        if noApk { record(["stage": "withoutAPK", "nativeProfile": false, "guestReset": false]) }
        for episode in firstEpisode...finalEpisode {
            try await ready(model)
            XCTAssertEqual(model.currentEpisodeIndex, episode)
            XCTAssertEqual(model.playbackRate, 1)
            XCTAssertFalse(try XCTUnwrap(model.player).isMuted)
            record(["stage": "ready", "episode": episode, "duration": model.duration, "position": model.currentTime, "video": true, "audio": true])
            if episode == firstEpisode, let path = ProcessInfo.processInfo.environment["THL_NATURAL_REIMPORT_PATH"] {
                let imported = try await Task.detached { try HongguoApkImporter(url: URL(fileURLWithPath: path)).extract() }.value
                try HongguoPlaybackProfileVault.save(imported)
                record(["stage": "profileReimport", "currentEpisode": episode, "restart": false])
            }
            if episode == finalEpisode { break }
            let deadline = Date().addingTimeInterval(max(180, model.duration * 1.3 + 40))
            var lastLogged = -1
            while model.currentEpisodeIndex == episode && Date() < deadline {
                guard model.errorMessage == nil else {
                    XCTFail(model.errorMessage ?? "Playback failed")
                    throw NSError(domain: "NaturalPlayback", code: 1)
                }
                let bucket = Int(model.currentTime) / 15
                if bucket != lastLogged {
                    lastLogged = bucket
                    record(["stage": "playing", "episode": episode, "position": model.currentTime, "duration": model.duration, "buffering": model.isBuffering])
                }
                try await Task.sleep(nanoseconds: 500_000_000)
            }
            XCTAssertEqual(model.currentEpisodeIndex, episode + 1)
            record(["stage": "autoNext", "from": episode, "to": model.currentEpisodeIndex])
        }
        XCTAssertNil(model.errorMessage)
        if let transientRead { XCTAssertGreaterThanOrEqual(transientRead.attempts, 1) }
        XCTAssertEqual(UserDefaults.standard.string(forKey: "thl_tv_hongguo_device_session"), savedGuest)
        record(["stage": "complete", "naturalCompleteEpisodes": completeEpisodes, "currentEpisode": model.currentEpisodeIndex, "seek": false])
        let bytes = try JSONSerialization.data(withJSONObject: events, options: [.prettyPrinted, .sortedKeys])
        let attachment = XCTAttachment(string: String(decoding: bytes, as: UTF8.self))
        attachment.name = "natural-playback.json"
        attachment.lifetime = .keepAlways
        add(attachment)
        print("THL_NATURAL_RESULT " + String(decoding: try JSONSerialization.data(withJSONObject: events, options: .sortedKeys), as: UTF8.self))
    }

    func testLiveReportedOverseasEpisodeAndAutomaticNext() async throws {
        try live()
        let data = try await detail("7697541703539887129")
        let episode = try XCTUnwrap(data.episodes.first { $0.number == 184 })
        let raw = try JSONSerialization.jsonObject(with: XCTUnwrap(episode.raw)) as? [String: Any]
        XCTAssertEqual(raw?["url"] as? String, "https://hongguoduanju.com/player/7697541703539887129/7701245171979029528")
        let suite = "THLRedLook.OverseasLive." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = PlayerViewModel(drama: data.drama, allEpisodes: data.episodes, repository: repository, store: LocalStore(defaults: defaults, cloudUpload: { _ in }))
        model.danmakuEnabled = false
        defer { model.onDisappear() }
        await model.preparePlayback(episodeIndex: 184)
        try await ready(model)
        XCTAssertEqual(model.currentEpisodeIndex, 184)
        print("THL_OVERSEAS_LIVE episode=184 firstFrame=true video=true audio=true")
        model.seekBy(seconds: max(0, model.duration - model.currentTime - 3))
        try await wait { model.currentEpisodeIndex == 185 && !model.isLoading && model.currentTime > 0.5 }
        try await ready(model)
        XCTAssertEqual(model.currentEpisodeIndex, 185)
        print("THL_OVERSEAS_LIVE episode=185 automaticNext=true firstFrame=true video=true audio=true")
    }

    func testLiveDiagnosticsRepeatedWithSavedSession() async throws {
        try live()
        guard let directory = ProcessInfo.processInfo.environment["THL_MATRIX_OUTPUT"] else { throw XCTSkip("Requires output directory") }
        var rows: [[String: Any]] = []
        for number in 1...5 {
            let started = Date()
            await SourceDiagnosticRunner.shared.run()
            let entries = SourceDiagnostics.shared.entries.filter { $0.at >= started && $0.context.hasPrefix("主动检测 ") }
            let row: [String: Any] = ["number": number, "result": SourceDiagnosticRunner.shared.result, "entries": entries.map { ["stage": $0.stage, "host": $0.host, "status": $0.status, "bytes": $0.bodyBytes ?? -1, "code": $0.errorCode, "sessionStatus": $0.sessionStatus] as [String: Any] }]
            rows.append(row)
            try JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys]).write(to: URL(fileURLWithPath: directory).appendingPathComponent("diagnostic-repeat.json"), options: .atomic)
            print("THL_DIAGNOSTIC_REPEAT round=\(number) result=\(SourceDiagnosticRunner.shared.result)")
            XCTAssertTrue(SourceDiagnosticRunner.shared.result.hasPrefix("检测完成"))
        }
    }

    func testLiveExpandedCatalogPlaybackMatrix() async throws {
        try live()
        guard let directory = ProcessInfo.processInfo.environment["THL_MATRIX_OUTPUT"] else { throw XCTSkip("Requires output directory") }
        let output = URL(fileURLWithPath: directory)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        var candidates: [(Drama, String)] = []
        var seen = Set<String>()
        var discovery: [[String: Any]] = []
        var results: [[String: Any]] = []
        func save() throws {
            let selected = candidates.map { ["id": $0.0.id, "seriesId": $0.0.cleanSourceId, "title": $0.0.title, "origin": $0.1] }
            let report: [String: Any] = ["appManifest": SourceDiagnostics.sourceManifest, "discovery": discovery, "candidates": selected, "results": results]
            try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: output.appendingPathComponent("matrix.json"), options: .atomic)
        }
        func append(_ items: [Drama], origin: String, limit: Int) -> Int {
            var added = 0
            for drama in items where candidates.count < 30 && added < limit {
                if seen.insert(drama.id).inserted { candidates.append((drama, origin)); added += 1 }
            }
            return added
        }
        if let path = ProcessInfo.processInfo.environment["THL_MATRIX_SELECTION"] {
            let raw = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: path))) as? [[String: String]] ?? []
            for item in raw {
                let id = try XCTUnwrap(item["id"])
                candidates.append((Drama(id: id, source: "hongguo", sourceId: item["seriesId"] ?? "", title: item["title"] ?? id), item["origin"] ?? "固定复验"))
            }
        } else {
            let categories = try await repository.loadCategories(source: "hongguo")
            for category in categories.prefix(4) {
                var remaining = 5
                for page in 1...2 where remaining > 0 {
                    do {
                        let data = try await repository.loadCatalog(source: "hongguo", category: category.id, page: page)
                        discovery.append(["origin": "找剧-" + category.name, "page": page, "count": data.items.count])
                        remaining -= append(data.items, origin: "找剧-" + category.name, limit: remaining)
                        if !data.hasMore { break }
                    } catch { discovery.append(["origin": "找剧-" + category.name, "error": SourceDiagnostics.redact(error.localizedDescription)]) }
                }
            }
            let session = UUID().uuidString
            for page in 1...2 {
                do {
                    let feed = try await repository.loadVideoFeed(page: page, session: session)
                    discovery.append(["origin": "推荐", "page": page, "count": feed.items.count])
                    _ = append(feed.items.map(\.drama), origin: "推荐", limit: 4)
                    if !feed.hasMore { break }
                } catch { discovery.append(["origin": "推荐", "error": SourceDiagnostics.redact(error.localizedDescription)]) }
            }
            for query in ["重生", "修仙", "千金", "萌宝", "觉醒", "悬疑", "亲戚", "系统"] where candidates.count < 30 {
                do {
                    let data = try await repository.loadCatalog(source: "hongguo", query: query)
                    discovery.append(["origin": "搜索-" + query, "count": data.items.count])
                    _ = append(data.items, origin: "搜索-" + query, limit: 2)
                } catch { discovery.append(["origin": "搜索-" + query, "error": SourceDiagnostics.redact(error.localizedDescription)]) }
            }
        }
        try save()
        XCTAssertGreaterThanOrEqual(candidates.count, 25)
        let history = LocalStore.shared.history
        let favorites = LocalStore.shared.followedDramas
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.playback, mode: .moviePlayback)
        try audio.setActive(true)
        for (index, candidate) in candidates.enumerated() {
            do {
                let data = try await repository.loadDetail(drama: candidate.0)
                let episodes = data.episodes.sorted { $0.number < $1.number }
                guard let first = episodes.first else { throw NSError(domain: "ExpandedPlayback", code: 1, userInfo: [NSLocalizedDescriptionKey: "No episode metadata"]) }
                var samples = [first]
                if index % 5 == 0, episodes.count > 2 { samples += [episodes[episodes.count / 2], episodes[episodes.count - 1]] }
                for episode in samples {
                    var row: [String: Any] = ["title": data.drama.title, "seriesId": data.drama.cleanSourceId, "origin": candidate.1, "episode": episode.number, "episodes": episodes.count, "chapterTarget": episode.rawChapter?["url"] as? String ?? ""]
                    try save()
                    print("THL_MATRIX_BEGIN series=\(data.drama.cleanSourceId) title=\(data.drama.title) episode=\(episode.number) origin=\(candidate.1)")
                    let started = Date()
                    var phase = "resolve"
                    do {
                        let plan = try await repository.resolvePlayback(drama: data.drama, episode: episode, episodeIndex: episode.number)
                        row["firstResolveSucceeded"] = true
                        row["quality"] = plan.quality
                        row["host"] = URL(string: plan.url)?.host ?? ""
                        row["encrypted"] = !plan.decryptionKey.isEmpty
                        row["preview"] = PlaybackPlan.isPublicPreviewURL(plan.url)
                        phase = "prepare"
                        let prepared = try await PlaybackAssetFactory.prepare(plan)
                        phase = "play"
                        let measured = try await measureExpandedPlayback(prepared, seconds: index % 6 == 0 ? 35 : 15)
                        row.merge(measured) { _, new in new }
                        row["firstPlaybackSucceeded"] = true
                        row["autoRecoveryNeeded"] = false
                        XCTAssertFalse(PlaybackPlan.isPublicPreviewURL(plan.url))
                    } catch {
                        row["firstPlaybackSucceeded"] = false
                        if phase == "resolve" { row["firstResolveSucceeded"] = false }
                        row["failedPhase"] = phase
                        row["firstError"] = SourceDiagnostics.redact(error.localizedDescription)
                        row["firstCode"] = (error as NSError).userInfo["diagnosticCode"] as? String ?? String((error as NSError).code)
                        row["requests"] = SourceDiagnostics.shared.entries.filter { $0.at >= started && $0.stage.contains("播放") }.map { ["stage": $0.stage, "host": $0.host, "status": $0.status, "bytes": $0.bodyBytes ?? -1, "code": $0.errorCode] as [String: Any] }
                        row["autoRecoveryNeeded"] = true
                        let suite = "THLRedLook.Expanded." + UUID().uuidString
                        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
                        let model = PlayerViewModel(drama: data.drama, allEpisodes: data.episodes, initialEpisodeIndex: episode.number, repository: repository, store: LocalStore(defaults: defaults, cloudUpload: { _ in }))
                        model.danmakuEnabled = false
                        await model.preparePlayback(episodeIndex: episode.number)
                        let deadline = Date().addingTimeInterval(75)
                        while model.errorMessage == nil, (model.isLoading || model.currentTime < 3), Date() < deadline { try await Task.sleep(nanoseconds: 100_000_000) }
                        row["recovered"] = model.errorMessage == nil && !model.isLoading && model.currentTime >= 3
                        row["recoveryError"] = SourceDiagnostics.redact(model.errorMessage ?? "")
                        row["recoveredPosition"] = model.currentTime
                        model.onDisappear()
                        defaults.removePersistentDomain(forName: suite)
                    }
                    row["sessionRecoveries"] = SourceDiagnostics.shared.entries.filter { $0.at >= started && $0.stage == "游客会话恢复" }.map(\.sessionStatus)
                    row["elapsedSeconds"] = Date().timeIntervalSince(started)
                    results.append(row)
                    try save()
                    print("THL_MATRIX " + String(decoding: try JSONSerialization.data(withJSONObject: row, options: [.sortedKeys]), as: UTF8.self))
                }
            } catch {
                results.append(["title": candidate.0.title, "seriesId": candidate.0.cleanSourceId, "origin": candidate.1, "failedPhase": "detail", "firstPlaybackSucceeded": false, "firstError": SourceDiagnostics.redact(error.localizedDescription)])
                try save()
            }
        }
        XCTAssertEqual(LocalStore.shared.history, history)
        XCTAssertEqual(LocalStore.shared.followedDramas, favorites)
        let failed = results.filter { $0["firstPlaybackSucceeded"] as? Bool != true }
        print("THL_MATRIX_SUMMARY dramas=\(candidates.count) episodes=\(results.count) firstFailures=\(failed.count)")
        XCTAssertTrue(failed.isEmpty, failed.map { ($0["title"] as? String ?? "") + " 第\($0["episode"] ?? 0)集 " + ($0["firstCode"] as? String ?? "") }.joined(separator: "; "))
    }

    private func measureExpandedPlayback(_ prepared: PreparedPlaybackAsset, seconds: Double) async throws -> [String: Any] {
        let item = AVPlayerItem(asset: prepared.asset)
        item.preferredForwardBufferDuration = 3
        let player = AVPlayer(playerItem: item)
        player.isMuted = false
        player.volume = 1
        var streamError: Error?
        let observer = NotificationCenter.default.addObserver(forName: .encryptedPlaybackFailed, object: prepared.asset, queue: .main) { notification in
            streamError = notification.userInfo?[NSUnderlyingErrorKey] as? Error
        }
        defer {
            NotificationCenter.default.removeObserver(observer)
            player.pause()
            player.replaceCurrentItem(with: nil)
            videoLayer?.player = nil
            if let file = prepared.decryptedURL { CENCMP4Decryptor.shared.removePlaybackCache(at: file) }
        }
        try attach(player)
        player.play()
        let readyDeadline = Date().addingTimeInterval(25)
        while item.status != .readyToPlay || videoLayer?.isReadyForDisplay != true {
            if let error = streamError ?? item.error { throw error }
            if Date() > readyDeadline { throw NSError(domain: "ExpandedPlayback", code: 2, userInfo: [NSLocalizedDescriptionKey: "Video first frame timeout"]) }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        let videos = try await item.asset.loadTracks(withMediaType: .video)
        let audios = try await item.asset.loadTracks(withMediaType: .audio)
        guard let video = videos.first, !audios.isEmpty else { throw NSError(domain: "ExpandedPlayback", code: 3, userInfo: [NSLocalizedDescriptionKey: "Missing video/audio track"]) }
        let size = try await video.load(.naturalSize)
        let duration = item.duration.seconds
        guard duration.isFinite, duration > 0 else { throw NSError(domain: "ExpandedPlayback", code: 4) }
        let target = min(seconds, max(0.5, duration - 0.5))
        let deadline = Date().addingTimeInterval(target + 20)
        while player.currentTime().seconds < target {
            if let error = streamError ?? item.error { throw error }
            if Date() > deadline { throw NSError(domain: "ExpandedPlayback", code: 5, userInfo: [NSLocalizedDescriptionKey: "Playback progress stalled"]) }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        var result: [String: Any] = ["duration": duration, "position": player.currentTime().seconds, "actualResolution": Int(min(abs(size.width), abs(size.height))), "video": true, "audioTrack": true, "muted": player.isMuted]
        if let statistics = await PlaybackAssetFactory.statistics(for: prepared.asset) { result["streamStatistics"] = statistics }
        return result
    }

    func testLiveSavedAndFreshSessionsResolveSameEpisode() async throws {
        try live()
        let recoveryKey = "thl_tv_hongguo_guest_recovery_v2_at"
        let oldRecovery = UserDefaults.standard.object(forKey: recoveryKey)
        UserDefaults.standard.removeObject(forKey: recoveryKey)
        defer { if let oldRecovery { UserDefaults.standard.set(oldRecovery, forKey: recoveryKey) } else { UserDefaults.standard.removeObject(forKey: recoveryKey) } }
        let cookies = (HTTPCookieStorage.shared.cookies ?? []).filter { $0.domain.contains("fqnovel") || $0.domain.contains("snssdk") }
        print("THL_SHARED_COOKIES count=\(cookies.count) names=\(cookies.map { $0.domain + ":" + $0.name }.sorted().joined(separator: ","))")
        let data = try await detail("7694896136963755032")
        let episode = try XCTUnwrap(data.episodes.first)
        for persistent in [true, false] {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: root) }
            let recorder = SourceDiagnostics()
            let bridge = NativeBridge(baseDirectory: root, diagnostics: recorder, diagnosticContext: "会话对比", persistentDeviceSession: persistent)
            let source = NativeRepository(bridge: bridge, playbackBridge: bridge)
            do {
                let plan = try await source.resolvePlayback(drama: data.drama, episode: episode, episodeIndex: 1)
                print("THL_SESSION_COMPARE saved=\(persistent) quality=\(plan.quality) success=true")
                XCTAssertEqual(plan.quality, 1080)
            } catch {
                for entry in recorder.entries { print("THL_SESSION_TRACE saved=\(persistent) stage=\(entry.stage) host=\(entry.host) status=\(entry.status) bytes=\(entry.bodyBytes ?? -1) code=\(entry.errorCode)") }
                print("THL_SESSION_COMPARE saved=\(persistent) success=false code=\((error as NSError).userInfo["diagnosticCode"] ?? "")")
                XCTFail(error.localizedDescription)
            }
        }
    }

    func testLive1080PrioritySwitchResolutionAndAutomaticNext() async throws {
        try live()
        let data = try await detail("7694896136963755032")
        let suite = "THLRedLook.Quality." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = PlayerViewModel(drama: data.drama, allEpisodes: data.episodes, repository: repository, preloadingRepository: repository, store: LocalStore(defaults: defaults, cloudUpload: { _ in }))
        model.danmakuEnabled = false
        defer { model.onDisappear() }
        func verifyResolution(_ expected: Int) async throws {
            try await ready(model)
            let item = try XCTUnwrap(model.player?.currentItem)
            let tracks = try await item.asset.loadTracks(withMediaType: .video)
            let track = try XCTUnwrap(tracks.first)
            let size = try await track.load(.naturalSize)
            XCTAssertEqual(Int(min(size.width, size.height)), expected)
            XCTAssertEqual(model.selectedQuality, expected)
            XCTAssertEqual(model.plan?.quality, expected)
            XCTAssertFalse(try XCTUnwrap(model.player).isMuted)
            print("THL_QUALITY actual=\(Int(min(size.width, size.height))) requested=\(model.requestedQuality) width=\(Int(size.width)) height=\(Int(size.height)) position=\(model.currentTime)")
        }
        XCTAssertEqual(model.requestedQuality, 0)
        await model.preparePlayback(episodeIndex: 1)
        try await verifyResolution(1080)
        XCTAssertTrue(model.qualityOptions.contains(720))
        XCTAssertTrue(model.qualityOptions.contains(360))
        model.seekBy(seconds: 12 - model.currentTime)
        try await wait(seconds: 15) { model.currentTime > 11 }
        model.togglePlayPause()
        let paused = model.currentTime
        await model.changeQuality(720)
        try await verifyResolution(720)
        XCTAssertEqual(model.requestedQuality, 720)
        XCTAssertFalse(model.wantsPlayback)
        XCTAssertEqual(model.currentTime, paused, accuracy: 0.8)
        model.togglePlayPause()
        model.seekBy(seconds: max(0, model.duration - model.currentTime - 3))
        try await wait { model.currentEpisodeIndex == 2 && !model.isLoading && model.currentTime > 0.5 }
        try await verifyResolution(1080)
        XCTAssertFalse(model.qualityOptions.contains(720))
        XCTAssertEqual(model.requestedQuality, 720)
        model.togglePlayPause()
        let nextPaused = model.currentTime
        await model.changeQuality(1080)
        try await verifyResolution(1080)
        XCTAssertFalse(model.wantsPlayback)
        XCTAssertEqual(model.currentTime, nextPaused, accuracy: 0.8)
        await model.changeQuality(0)
        try await verifyResolution(1080)
        XCTAssertEqual(model.requestedQuality, 0)
        print("THL_QUALITY_RESULT default1080=true switch720=true autoNext1080Fallback=true requested720Preserved=true switch1080=true automatic1080=true pauseAndProgressPreserved=true")
    }

    func testLiveFullEpisodesPastThirtySecondsAndLegacyPreviewRecovery() async throws {
        try live()
        let savedGuest = try existingGuest()
        OfficialModelFailureProtocol.configure(blockLegacyBatch: false, missingModel: true)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [OfficialModelFailureProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let bridge = NativeBridge(baseDirectory: root, httpSession: session, diagnostics: SourceDiagnostics(), diagnosticContext: "完整分集验证", persistentDeviceSession: true)
        let source = NativeRepository(bridge: bridge, playbackBridge: bridge)
        for (series, number, minimumDuration) in [("7694896136963755032", 1, 150.0), ("7688558312157088793", 1, 120.0), ("7697541703539887129", 184, 60.0)] {
            let detail = try await source.loadDetail(drama: Drama(id: "hongguo:" + series, source: "hongguo", sourceId: series, title: "完整播放验证"))
            let original = try XCTUnwrap(detail.episodes.first { $0.number == number })
            let raw = try XCTUnwrap(original.rawChapter)
            let target = try XCTUnwrap(raw["url"] as? String)
            let vid = try XCTUnwrap(URL(string: target)?.pathComponents.last)
            let preview = "https://hongguoduanju.com/video/public/" + vid + "/360p.mp4"
            let legacy = Episode(id: original.id, title: original.title, number: original.number, raw: try JSONSerialization.data(withJSONObject: ["url": preview]))
            let episodes = detail.episodes.map { $0.number == number ? legacy : $0 }
            let suite = "THLRedLook.FullEpisode." + UUID().uuidString
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            let model = PlayerViewModel(drama: detail.drama, allEpisodes: episodes, repository: source, preloadingRepository: source, store: LocalStore(defaults: defaults, cloudUpload: { _ in }))
            model.danmakuEnabled = false
            defer { model.onDisappear() }
            await model.preparePlayback(episodeIndex: number)
            try await ready(model)
            XCTAssertGreaterThan(model.duration, minimumDuration)
            XCTAssertEqual(model.plan?.quality, 1080)
            XCTAssertEqual(model.selectedQuality, 1080)
            XCTAssertFalse(PlaybackPlan.isPublicPreviewURL(model.plan?.url ?? ""))
            XCTAssertFalse(model.plan?.decryptionKey.isEmpty ?? true)
            try await wait(seconds: 55) { model.currentTime > 32 && !model.isBuffering }
            XCTAssertEqual(model.currentEpisodeIndex, number)
            XCTAssertTrue(try XCTUnwrap(model.player).rate > 0)
            XCTAssertFalse(try XCTUnwrap(model.player).isMuted)
            XCTAssertNil(model.errorMessage)
            print("THL_FULL_EPISODE series=\(series) episode=\(number) quality=\(model.selectedQuality) duration=\(model.duration) naturalPosition=\(model.currentTime) legacyPreviewRecovered=true")
            if number == 184 {
                model.seekBy(seconds: max(0, model.duration - model.currentTime - 3))
                try await wait { model.currentEpisodeIndex == 185 && !model.isLoading && model.currentTime > 0.5 }
                try await ready(model)
                XCTAssertGreaterThan(model.duration, 30)
                XCTAssertEqual(model.selectedQuality, 1080)
            }
            model.onDisappear()
        }
        XCTAssertGreaterThanOrEqual(OfficialModelFailureProtocol.count, 1)
        XCTAssertEqual(OfficialModelFailureProtocol.webCount, 0)
        XCTAssertEqual(OfficialModelFailureProtocol.registrationCount, 0)
        XCTAssertTrue(UserDefaults.standard.string(forKey: "thl_tv_hongguo_device_session") == savedGuest)
    }

    func testEncryptedPlaybackRecoversLaterRangeFailures() async throws {
        guard let base = ProcessInfo.processInfo.environment["THL_FAULT_SERVER"] else { throw XCTSkip("Requires synthetic range server") }
        for mode in ["503", "403"] {
            _ = try await URLSession.shared.data(from: URL(string: base + "/reset")!)
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: root) }
            let bridge = NativeBridge(baseDirectory: root, persistentDeviceSession: false)
            let script = """
            const meta={id:'synthetic',name:'Synthetic',version:'1.0.0'};
            let calls=0;
            const spider={play:async function(){calls++;return {url:'\(base)/video.mp4?attempt='+calls,decryptionKey:'00112233445566778899aabbccddeeff',quality:360,qualities:[360],expiresAt:Date.now()+60000};}};
            """
            _ = try await bridge.request(action: "jsSource.saveAndLoad", payload: ["fileName": "synthetic.js", "script": script])
            let source = NativeRepository(bridge: bridge, playbackBridge: bridge)
            let suite = "THLRedLook.Midstream." + UUID().uuidString
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            let episode = Episode(id: "1", title: "合成分集", number: 1, raw: try JSONSerialization.data(withJSONObject: ["url": "1"]))
            let recorder = SourceDiagnostics()
            let model = PlayerViewModel(drama: Drama(id: "synthetic:stream", source: "synthetic", sourceId: "stream", title: "合成断流恢复"), allEpisodes: [episode], repository: source, preloadingRepository: source, store: LocalStore(defaults: defaults, cloudUpload: { _ in }), diagnostics: recorder)
            model.danmakuEnabled = false
            defer { model.onDisappear() }
            await model.preparePlayback(episodeIndex: 1)
            try await ready(model)
            let player = try XCTUnwrap(model.player)
            let item = try XCTUnwrap(player.currentItem)
            let url = try XCTUnwrap(model.plan?.url)
            let position = model.currentTime
            let interruptedAt = Date()
            _ = try await URLSession.shared.data(from: URL(string: base + "/arm?mode=" + mode)!)
            try await wait(seconds: 35) { model.currentTime > position + 5 && !model.isLoading && (mode == "503" || model.plan?.url != url) }
            let (data, _) = try await URLSession.shared.data(from: URL(string: base + "/metrics")!)
            let metrics = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertGreaterThanOrEqual(metrics["failures"] as? Int ?? 0, mode == "503" ? 2 : 1)
            XCTAssertNil(model.errorMessage)
            XCTAssertEqual(model.currentEpisodeIndex, 1)
            XCTAssertTrue(model.player === player)
            XCTAssertFalse(player.isMuted)
            if mode == "503" {
                XCTAssertTrue(player.currentItem === item)
                XCTAssertEqual(model.plan?.url, url)
                XCTAssertTrue(recorder.entries.isEmpty)
            } else {
                XCTAssertFalse(player.currentItem === item)
                XCTAssertLessThan(Date().timeIntervalSince(interruptedAt), 12)
                XCTAssertTrue(recorder.entries.contains { $0.stage == "播放恢复 第1集" && $0.errorCode == "MEDIA_HTTP_403" })
                try await ready(model)
            }
            print("THL_MIDSTREAM mode=\(mode) failures=\(metrics["failures"] ?? 0) positionBefore=\(position) positionAfter=\(model.currentTime) sameItem=\(player.currentItem === item) manualRetry=false")
            model.onDisappear()
        }
    }

    func testPublicPreviewCannotBeReusedOrPreparedAsFullEpisode() async throws {
        let plan = PlaybackPlan(url: "https://hongguoduanju.com/video/public/7694898085759028248/360p.mp4", quality: 360)
        XCTAssertFalse(plan.isReusable())
        do {
            _ = try await PlaybackAssetFactory.prepare(plan)
            XCTFail("Preview must be rejected before AVPlayer setup")
        } catch {
            XCTAssertEqual((error as NSError).userInfo["diagnosticCode"] as? String, "PREVIEW_STREAM_REJECTED")
        }
        XCTAssertTrue(PlaybackPlan(url: "https://fixture.qznovelvod.com/full360.mp4", quality: 360).isReusable())
    }

    private func existingGuest() throws -> String {
        let json = UserDefaults.standard.string(forKey: "thl_tv_hongguo_device_session") ?? ""
        let value = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        let valid = ["iid", "device_id"].allSatisfy {
            (value?[$0] as? String)?.range(of: "^[1-9][0-9]{9,23}$", options: .regularExpression) != nil
        }
        try XCTSkipUnless(valid, "Requires an existing THL guest session")
        return json
    }

    private func verifyOfficialFallback(single: Bool) async throws {
        try live()
        let savedGuest = try existingGuest()
        OfficialModelFailureProtocol.configure(blockLegacyBatch: single)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [OfficialModelFailureProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let recorder = SourceDiagnostics()
        let bridge = NativeBridge(baseDirectory: root, httpSession: session, diagnostics: recorder, diagnosticContext: "官方备用实播", persistentDeviceSession: true)
        let repository = NativeRepository(bridge: bridge, playbackBridge: bridge)
        let data = try await repository.loadDetail(drama: Drama(id: "hongguo:7697541703539887129", source: "hongguo", sourceId: "7697541703539887129", title: "用户反馈分集"))
        let suite = "THLRedLook.OfficialFallback." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = PlayerViewModel(drama: data.drama, allEpisodes: data.episodes, repository: repository, preloadingRepository: repository, store: LocalStore(defaults: defaults, cloudUpload: { _ in }))
        model.danmakuEnabled = false
        defer { model.onDisappear() }
        await model.preparePlayback(episodeIndex: 184)
        try await ready(model)
        XCTAssertEqual(model.currentEpisodeIndex, 184)
        XCTAssertFalse(try XCTUnwrap(model.plan).decryptionKey.isEmpty)
        XCTAssertEqual(OfficialModelFailureProtocol.count, single ? 2 : 1)
        model.seekBy(seconds: max(0, model.duration - model.currentTime - 3))
        try await wait { model.currentEpisodeIndex == 185 && !model.isLoading && model.currentTime > 0.5 }
        try await ready(model)
        XCTAssertEqual(OfficialModelFailureProtocol.count, single ? 2 : 1)
        let path = single ? "/novel/player/video_model/v1/" : "/novel/player/multi_video_model/v1/"
        let host = single ? "reading.snssdk.com" : "api5-normal-sinfonlineb.fqnovel.com"
        XCTAssertGreaterThanOrEqual(recorder.entries.filter { $0.stage == "播放解析" && $0.host == host && $0.url.contains(path) && !$0.failed }.count, 2)
        XCTAssertTrue(UserDefaults.standard.string(forKey: "thl_tv_hongguo_device_session") == savedGuest)
        XCTAssertEqual(OfficialModelFailureProtocol.registrationCount, 0)
        print("THL_OFFICIAL_FALLBACK single=\(single) episodes=184,185 video=true audio=true autoNext=true failedRouteNotRepeated=true")
    }

    func testLiveOfficialReadingBatchRecoversPrimaryEmptyResponse() async throws {
        try await verifyOfficialFallback(single: false)
    }

    func testLiveOfficialSingleEndpointRecoversBatchEmptyResponses() async throws {
        try await verifyOfficialFallback(single: true)
    }

    func testLiveRapidEpisodeChangeAndExitCancellation() async throws {
        try live()
        let detail = try await detail("7694896136963755032")
        let model = try model(detail)
        let pending = Task { await model.preparePlayback(episodeIndex: 1) }
        try await Task.sleep(nanoseconds: 100_000_000)
        await model.preparePlayback(episodeIndex: 2)
        await pending.value
        try await ready(model)
        XCTAssertEqual(model.currentEpisodeIndex, 2)
        let closing = Task { await model.preparePlayback(episodeIndex: 3) }
        try await Task.sleep(nanoseconds: 100_000_000)
        model.onDisappear()
        await closing.value
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertNil(model.player)
        XCTAssertNil(model.plan)
        print("THL_TV_CANCELLATION latestEpisode=true exitReleased=true")
    }

    func testLiveStallWithoutNativeErrorRecovers() async throws {
        try live()
        let detail = try await detail("7694896136963755032")
        let model = try model(detail)
        defer { model.onDisappear() }
        await model.preparePlayback(episodeIndex: 1)
        try await ready(model)
        let first = try XCTUnwrap(model.plan).url
        let position = model.currentTime
        let started = Date()
        model.player?.pause()
        try await wait { !model.isPlaying }
        XCTAssertTrue(model.wantsPlayback)
        try await wait { !model.isLoading && model.plan?.url != first && model.currentTime > position + 0.5 }
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(started), 18)
        try await ready(model)
        print("THL_TV_STALL noNativeError=true resumed=true firstFrame=true audio=true")
    }

    func testLiveYaoFifthAndFourthSeasonFrames() async throws {
        try live()
        await JSSourceService.shared.initialize()
        let catalog = try await repository.loadCatalog(source: "hongguo", query: "满院亲戚全是上古大妖", force: true)
        let suite = "THLRedLook.QA.YaoSeasons." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = LocalStore(defaults: defaults, cloudUpload: { _ in })
        for (season, id, number) in [(5, "7695704804978330649", 1), (4, "7688558312157088793", 4)] {
            let drama = try XCTUnwrap(catalog.items.first { $0.sourceId == id })
            let data = try await repository.loadDetail(drama: drama)
            XCTAssertEqual(data.drama.sourceId, id)
            XCTAssertGreaterThan(data.episodes.count, 100)
            let model = PlayerViewModel(drama: data.drama, allEpisodes: data.episodes, repository: repository, store: store)
            model.danmakuEnabled = false
            defer { model.onDisappear() }
            await model.preparePlayback(episodeIndex: number)
            try await ready(model)
            let item = try XCTUnwrap(model.player?.currentItem)
            let audio = try await item.asset.loadTracks(withMediaType: .audio)
            print("THL_TV_YAO_NATIVE season=\(season) episode=\(number) series=\(id) firstFrame=true audioTracks=\(audio.count) duration=\(Int(model.duration)) episodes=\(data.episodes.count) encrypted=\(!(model.plan?.decryptionKey.isEmpty ?? true))")
            if season == 4 {
                model.seekBy(seconds: model.duration - model.currentTime - 1)
                try await wait(seconds: 120) { model.currentEpisodeIndex == number + 1 && !model.isLoading && model.currentTime > 0.5 }
                try await ready(model)
                XCTAssertEqual(model.currentEpisodeIndex, 5)
                print("THL_TV_YAO_NATIVE autoNext=true season=4 episode=5 firstFrame=true audio=true")
            }
            model.onDisappear()
        }
    }

    func testLiveStaleSeasonIdentityAndProgress() async throws {
        try live()
        await JSSourceService.shared.initialize()
        let suite = "THLRedLook.QA.StaleSeasons." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let oldFourth = Drama(id: "hongguo:7688558312157089000", sourceId: "7688558312157089000", title: "满院亲戚全是上古大妖第四季")
        let oldSecond = Drama(id: "hongguo:7678338044344159000", sourceId: "7678338044344159000", title: "满院亲戚全是上古大妖第二季")
        let fifth = Drama(id: "hongguo:7695704804978330649", sourceId: "7695704804978330649", title: "满院亲戚全是上古大妖第五季")
        let unrelated = Drama(id: "test_stale_preservation", title: "合成本地记录")
        let seed = LocalStore(defaults: defaults, cloudUpload: { _ in })
        XCTAssertTrue(seed.followedDramas.isEmpty)
        XCTAssertTrue(seed.history.isEmpty)
        seed.setFollowState(drama: oldFourth, state: .watched)
        seed.setFollowState(drama: oldSecond, state: .watching)
        for (drama, episode) in [(fifth, 11), (oldFourth, 12), (oldSecond, 5), (unrelated, 3)] {
            seed.recordWatch(drama: drama, episode: episode, position: 7, duration: 160)
        }
        let store = LocalStore(defaults: defaults, cloudUpload: { _ in })
        XCTAssertEqual(store.followedDramas.count, 2)
        let detailModel = DetailViewModel(drama: fifth, repository: repository, store: store)
        await detailModel.loadDetail()
        XCTAssertNil(detailModel.errorMessage)
        XCTAssertEqual(store.followState(for: "hongguo:7688558312157088793"), .watched)
        XCTAssertEqual(store.followState(for: "hongguo:7678338044344159256"), .watching)
        for (target, expected, number) in [(fifth, "7695704804978330649", 11), (oldFourth, "7688558312157088793", 12), (oldSecond, "7678338044344159256", 5)] {
            if target.id != fifth.id { await detailModel.switchToDrama(target) }
            XCTAssertNil(detailModel.errorMessage)
            let data = try XCTUnwrap(detailModel.detail)
            XCTAssertEqual(data.drama.cleanSourceId, expected)
            XCTAssertEqual(detailModel.lastWatchEntry?.episode, number)
            XCTAssertEqual(detailModel.lastWatchEntry?.position, 7)
            let player = PlayerViewModel(drama: data.drama, allEpisodes: data.episodes, repository: repository, store: store)
            player.danmakuEnabled = false
            defer { player.onDisappear() }
            await player.preparePlayback(episodeIndex: number, seekTo: 7)
            try await ready(player)
            try await wait(seconds: 20) { player.currentTime > 7.5 && player.isPlaying }
            print("THL_TV_STALE_NATIVE series=\(expected) episode=\(number) resume=true firstFrame=true audio=true")
            if target.id == oldFourth.id {
                await player.preparePlayback(episodeIndex: 1)
                try await ready(player)
                player.seekBy(seconds: player.duration - player.currentTime - 1)
                try await wait { player.currentEpisodeIndex == 2 && !player.isLoading && player.currentTime > 0.5 }
                try await ready(player)
                print("THL_TV_STALE_NATIVE season=4 selection=1 autoNext=2 firstFrame=true audio=true")
            }
            if target.id == oldSecond.id {
                await player.preparePlayback(episodeIndex: 13)
                try await ready(player)
                print("THL_TV_STALE_NATIVE season=2 selection=13 firstFrame=true audio=true")
            }
            player.onDisappear()
        }
        let direct = DetailViewModel(drama: oldFourth, repository: repository, store: store)
        await direct.loadDetail()
        XCTAssertNil(direct.errorMessage)
        XCTAssertEqual(direct.drama.cleanSourceId, "7688558312157088793")
        XCTAssertEqual(direct.lastWatchEntry?.episode, 2)
        let reloaded = LocalStore(defaults: defaults, cloudUpload: { _ in })
        XCTAssertEqual(reloaded.followedDramas.count, 2)
        XCTAssertFalse(reloaded.history.contains { [oldFourth.id, oldSecond.id].contains($0.drama.id) })
        XCTAssertEqual(reloaded.followState(for: direct.drama.id), .watched)
        XCTAssertEqual(reloaded.getWatchEntry(dramaId: unrelated.id), seed.getWatchEntry(dramaId: unrelated.id))
        let stalePlayer = PlayerViewModel(drama: oldSecond, allEpisodes: [], repository: repository, store: store)
        stalePlayer.danmakuEnabled = false
        defer { stalePlayer.onDisappear() }
        await stalePlayer.preparePlayback(episodeIndex: 5)
        try await ready(stalePlayer)
        XCTAssertEqual(stalePlayer.drama.cleanSourceId, "7678338044344159256")
        stalePlayer.onDisappear()
        print("THL_TV_STALE_NATIVE oldFavorite=true directPlayer=true persisted=true favorites=true unrelatedHistory=true")
    }

    func testLiveDiscoveryCursorSurvivesSourceRefresh() async throws {
        try live()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("THLDiscoveryCursor-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let bridge = NativeBridge(baseDirectory: directory)
        let first = try await bridge.request(action: "recommendations", payload: ["category": "real-drama", "page": 1])
        XCTAssertTrue(first["hasMore"] as? Bool ?? false)
        _ = try await bridge.request(action: "jsSource.scan", payload: [:])
        let second = try await bridge.request(action: "recommendations", payload: ["category": "real-drama", "page": 2])
        XCTAssertFalse((second["items"] as? [[String: Any]] ?? []).isEmpty)
        _ = try await bridge.request(action: "jsSource.saveAndLoad", payload: ["script": BuiltInHongguoJSContent, "fileName": "hongguo.js", "autoSelect": true])
        let third = try await bridge.request(action: "recommendations", payload: ["category": "real-drama", "page": 3])
        XCTAssertFalse((third["items"] as? [[String: Any]] ?? []).isEmpty)
        let board = "hongguo-app:human:human_hot_sc"
        _ = try await bridge.request(action: "rankings", payload: ["board": board, "page": 1])
        _ = try await bridge.request(action: "jsSource.scan", payload: [:])
        let rankingNext = try await bridge.request(action: "rankings", payload: ["board": board, "page": 2])
        XCTAssertFalse((rankingNext["items"] as? [[String: Any]] ?? []).isEmpty)
        print("THL_TV_DISCOVERY_CURSOR scan=true unchangedImport=true recommendations=3 ranking=2 retained=true")
    }

    func testLiveHongguoDownloadAndOfflinePlayback() async throws {
        try live()
        await JSSourceService.shared.initialize()
        let catalog = try await repository.loadCatalog(source: "hongguo", page: 1)
        let drama = try XCTUnwrap(catalog.items.first)
        let detail = try await repository.loadDetail(drama: drama)
        let firstEp = try XCTUnwrap(detail.episodes.first)

        let svc = DownloadService.shared
        let jobId = "\(detail.drama.id)_\(firstEp.id)"
        svc.deleteJob(id: jobId)
        defer { svc.deleteJob(id: jobId) }

        svc.enqueue(drama: detail.drama, episodes: [firstEp])

        let deadline = Date().addingTimeInterval(90)
        while Date() < deadline {
            if let job = svc.jobs.first(where: { $0.id == jobId }), job.isCompleted || job.state == "failed" {
                break
            }
            try await Task.sleep(nanoseconds: 500_000_000)
        }

        let job = try XCTUnwrap(svc.jobs.first(where: { $0.id == jobId }))
        print("LIVE_DOWNLOAD_JOB state=\(job.state) error=\(job.error) bytes=\(job.bytes) localPath=\(job.localPath ?? "nil")")
        XCTAssertTrue(job.isCompleted, "Download failed: \(job.error)")

        let localURL = try XCTUnwrap(svc.completedLocalURL(dramaId: detail.drama.id, episodeId: firstEp.id))
        print("LIVE_DOWNLOAD_LOCAL_URL url=\(localURL.absoluteString)")

        let offlineDetail = DramaDetail(drama: job.drama, episodes: [job.episode], warning: "")
        let playerModel = try model(offlineDetail)
        defer { playerModel.onDisappear() }
        await playerModel.preparePlayback(episodeIndex: job.episode.number)
        try await ready(playerModel)
        print("LIVE_OFFLINE_PLAYBACK duration=\(playerModel.duration) currentTime=\(playerModel.currentTime) planURL=\(playerModel.plan?.url ?? "nil")")
    }

}

@MainActor
final class ContinuousPlaybackTests: XCTestCase {
    private var roots: [URL] = []

    override func tearDown() {
        roots.forEach { try? FileManager.default.removeItem(at: $0) }
        roots = []
        super.tearDown()
    }

    private func repository(mode: String, recorder: SourceDiagnostics = SourceDiagnostics(), long: Bool = false) async throws -> (NativeRepository, NativeBridge) {
        guard let path = ProcessInfo.processInfo.environment[long ? "THL_SYNTHETIC_LONG_VIDEO" : "THL_SYNTHETIC_VIDEO"] else { throw XCTSkip("Requires generated video fixture") }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        roots.append(root)
        let video = root.appendingPathComponent("synthetic.mp4")
        try FileManager.default.copyItem(at: URL(fileURLWithPath: path), to: video)
        let encoded = String(decoding: try JSONSerialization.data(withJSONObject: video.absoluteString, options: .fragmentsAllowed), as: UTF8.self)
        let behavior: String
        switch mode {
        case "denied": behavior = "throw Object.assign(new Error('synthetic failure'),{code:'BUSINESS_REJECTED'});"
        case "slowSecond": behavior = "if(id==='2'){const end=Date.now()+1200;while(Date.now()<end){}}"
        case "slow": behavior = "const stop=Date.now()+4000;while(Date.now()<stop){};"
        case "transientWindow": behavior = "if(!firstFailure)firstFailure=Date.now();if(Date.now()-firstFailure<3000)throw Object.assign(new Error('synthetic temporary outage'),{code:'HTTP_503'});"
        case "retry": behavior = "if(id==='2'&&calls[id]===1)throw Object.assign(new Error('synthetic transient failure'),{code:'HTTP_503'});"
        case "error": behavior = "return {url:'',error:'MEDIA_HTTP_403'};"
        default: behavior = ""
        }
        let script = """
        const meta={id:'synthetic',name:'Synthetic',version:'1.0.0'};
        const calls={};
        let firstFailure=0;
        const spider={play:async function(flag,id){calls[id]=(calls[id]||0)+1;\(behavior)return {url:\(encoded),quality:\(mode == "normal" ? 360 : 480),expiresAt:Date.now()+\(mode == "expired" ? 500 : 60000)};},search:async function(){return {list:[{vod_id:'counts',vod_name:JSON.stringify(calls)}],page:1,pagecount:1};}};
        """
        let bridge = NativeBridge(baseDirectory: root, diagnostics: recorder, diagnosticContext: "合成 \(mode)", persistentDeviceSession: false)
        _ = try await bridge.request(action: "jsSource.saveAndLoad", payload: ["fileName": "synthetic.js", "script": script])
        return (NativeRepository(bridge: bridge, playbackBridge: bridge), bridge)
    }

    private func calls(_ repository: NativeRepository, episode: Int) async throws -> Int {
        let result = try await repository.loadCatalog(source: "synthetic", query: "counts")
        let text = try XCTUnwrap(result.items.first?.title)
        let data = try XCTUnwrap(text.data(using: .utf8))
        return (try JSONSerialization.jsonObject(with: data) as? [String: Int])?[String(episode)] ?? 0
    }

    private func model(foreground: NativeRepository, preloading: NativeRepository, diagnostics: SourceDiagnostics = SourceDiagnostics()) throws -> PlayerViewModel {
        let suite = "THLRedLook.Continuous." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let episodes = try (1...4).map { index in
            Episode(id: String(index), title: "合成第\(index)集", number: index, raw: try JSONSerialization.data(withJSONObject: ["url": String(index)]))
        }
        let model = PlayerViewModel(drama: Drama(id: "synthetic:series", source: "synthetic", sourceId: "series", title: "合成连续播放"), allEpisodes: episodes, repository: foreground, preloadingRepository: preloading, store: LocalStore(defaults: defaults, cloudUpload: { _ in }), diagnostics: diagnostics)
        model.danmakuEnabled = false
        return model
    }

    private func wait(seconds: Double = 15, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition(), Date() < deadline { try await Task.sleep(nanoseconds: 50_000_000) }
        XCTAssertTrue(condition())
        guard condition() else { throw NSError(domain: "ContinuousPlaybackTests", code: 1) }
    }

    func testDanmakuClockTracksPlaybackBetweenProgressCallbacks() async throws {
        let (repository, _) = try await repository(mode: "normal", long: true)
        let model = try model(foreground: repository, preloading: repository)
        defer { model.onDisappear() }
        await model.preparePlayback(episodeIndex: 1)
        try await wait { model.currentTime > 1 && model.isPlaying }
        let player = try XCTUnwrap(model.player)
        func renderedTime() -> Double {
            TVDanmakuView(danmakus: [], position: model.currentTime,
                          anchor: model.playbackClockDate, rate: Double(model.playbackRate),
                          moving: model.isPlaying).playbackTime(at: Date())
        }
        var largestError = 0.0
        var largestStep = 0.0
        var previousTime = renderedTime()
        for _ in 0..<120 {
            try await Task.sleep(nanoseconds: 16_666_667)
            let time = renderedTime()
            largestError = max(largestError, abs(time - player.currentTime().seconds))
            largestStep = max(largestStep, time - previousTime)
            previousTime = time
        }
        XCTAssertLessThan(largestError, 0.1)
        XCTAssertLessThan(largestStep, 0.15)
        model.togglePlayPause()
        let paused = renderedTime()
        try await Task.sleep(nanoseconds: 1_100_000_000)
        XCTAssertEqual(renderedTime(), paused, accuracy: 0.1)
        model.setRate(2)
        model.togglePlayPause()
        try await wait { model.isPlaying && player.rate == 2 }
        try await Task.sleep(nanoseconds: 1_100_000_000)
        XCTAssertEqual(renderedTime(), player.currentTime().seconds, accuracy: 0.1)
        model.seekBy(seconds: 12 - model.currentTime)
        try await wait { player.currentTime().seconds >= 12 && model.currentTime >= 12 }
        XCTAssertEqual(renderedTime(), player.currentTime().seconds, accuracy: 0.15)
        print("THL_DANMAKU_CLOCK maxError=\(largestError) maxStep=\(largestStep) pause=true rate2=true seek=true")
    }

    func testReleasedObserverIgnoresQueuedEndAndStopsClockCallbacks() async throws {
        guard let path = ProcessInfo.processInfo.environment["THL_SYNTHETIC_VIDEO"] else { throw XCTSkip("Requires generated video fixture") }
        let item = AVPlayerItem(url: URL(fileURLWithPath: path))
        let player = AVPlayer(playerItem: item)
        let observer = PlayerObserverManager()
        var events = 0
        observer.attach(to: player, item: item, seekTo: 0, playbackRate: 1, isFeedMode: false,
            onPlayingChanged: { _ in events += 1 }, onBufferingChanged: { _ in events += 1 },
            onReadyToPlay: { _, _ in events += 1 }, onTimeUpdated: { _ in events += 1 },
            onItemEnded: { events += 1 }, onError: { _ in events += 1 })
        NotificationCenter.default.post(name: .AVPlayerItemDidPlayToEndTime, object: item)
        observer.release()
        player.play()
        try await Task.sleep(nanoseconds: 1_500_000_000)
        player.pause()
        XCTAssertEqual(events, 0)
    }

    func testDisplayUpdatesCannotResumeModelOwnedPausedPlayer() async throws {
        let (repository, _) = try await repository(mode: "normal")
        let model = try model(foreground: repository, preloading: repository)
        defer { model.onDisappear() }
        await model.preparePlayback(episodeIndex: 1)
        try await wait { model.currentTime > 0.5 }
        let player = try XCTUnwrap(model.player)
        let container = AVPlayerContainerView()
        container.managesPlayback = false
        container.player = player
        model.togglePlayPause()
        let position = player.currentTime().seconds
        for _ in 0..<4 {
            container.playbackRate = 1
            NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        XCTAssertEqual(player.rate, 0)
        XCTAssertEqual(player.currentTime().seconds, position, accuracy: 0.1)
        container.cleanup()
        await model.selectEpisode(number: 2)
        try await wait { model.currentEpisodeIndex == 2 && model.currentTime > 0.5 && model.isPlaying }
        XCTAssertTrue(model.wantsPlayback)
    }

    func testFeedCacheCannotStopOrEvictTransferredPlayer() async throws {
        guard let path = ProcessInfo.processInfo.environment["THL_SYNTHETIC_VIDEO"] else { throw XCTSkip("Requires generated video fixture") }
        let url = URL(fileURLWithPath: path)
        let cache = VideoCacheManager.shared
        cache.preload(asset: AVURLAsset(url: url), for: url.absoluteString, namespace: "test-feed")
        let player = try XCTUnwrap(cache.takePlayer(for: url.absoluteString, namespace: "test-feed"))
        let item = player.currentItem
        player.play()
        try await wait { player.currentTime().seconds > 0.5 }
        let position = player.currentTime().seconds
        cache.clearNamespace("test-feed")
        try await Task.sleep(nanoseconds: 1_500_000_000)
        XCTAssertTrue(player.currentItem === item)
        XCTAssertGreaterThan(player.currentTime().seconds, position + 0.5)
        XCTAssertFalse(player.isMuted)
        player.pause()
    }

    func testNativeBridgeTimeoutDoesNotDeadlockCompletion() async throws {
        let bridge = NativeBridge(persistentDeviceSession: false)
        let context = try XCTUnwrap(JSContext())
        let start = Date()
        let result = await bridge.evalAsync(context: context, scriptExpr: "(()=>{let end=Date.now()+16000;while(Date.now()<end){};return 1;})()")
        XCTAssertEqual(result?["code"] as? String, "TIMEOUT")
        XCTAssertLessThan(Date().timeIntervalSince(start), 17)
        let next = await bridge.evalAsync(context: context, scriptExpr: "42")
        XCTAssertEqual((next?["data"] as? NSNumber)?.intValue, 42)
        XCTAssertLessThan(Date().timeIntervalSince(start), 20)
    }

    func testNewSelectionWinsOverDelayedPreviousResolution() async throws {
        let (repository, _) = try await repository(mode: "slowSecond")
        let model = try model(foreground: repository, preloading: repository)
        defer { model.onDisappear() }
        await model.preparePlayback(episodeIndex: 1)
        try await wait { model.currentTime > 0.5 }
        let first = Task { await model.selectEpisode(number: 2) }
        try await Task.sleep(nanoseconds: 100_000_000)
        let second = Task { await model.selectEpisode(number: 3) }
        await first.value; await second.value
        try await wait { model.currentEpisodeIndex == 3 && model.currentTime > 0.5 && model.isPlaying }
        let item = model.player?.currentItem
        let position = model.currentTime
        try await Task.sleep(nanoseconds: 1_500_000_000)
        XCTAssertEqual(model.currentEpisodeIndex, 3)
        XCTAssertTrue(model.player?.currentItem === item)
        XCTAssertGreaterThan(model.currentTime, position + 0.5)
    }

    func testPlanExpiryUsesSafetyWindow() {
        let date = Date(timeIntervalSince1970: 1000)
        XCTAssertFalse(PlaybackPlan(url: "https://example.invalid/video", expiresAt: 1_002_000).isReusable(at: date))
        XCTAssertTrue(PlaybackPlan(url: "https://example.invalid/video", expiresAt: 1_030_000).isReusable(at: date))
        XCTAssertTrue(PlaybackPlan(url: "file:///synthetic", expiresAt: 1, local: true).isReusable(at: date))
    }

    func testExpiredNextEpisodeIsResolvedAgainOnAutomaticAdvance() async throws {
        let (foreground, _) = try await repository(mode: "normal")
        let (prefetch, _) = try await repository(mode: "expired")
        let model = try model(foreground: foreground, preloading: prefetch)
        defer { model.onDisappear() }
        await model.preparePlayback(episodeIndex: 1)
        try await wait { !model.isLoading && model.currentTime > 0.5 }
        model.seekBy(seconds: 4 - model.currentTime)
        try await Task.sleep(nanoseconds: 2_000_000_000)
        let prefetchCount = try await calls(prefetch, episode: 2)
        XCTAssertEqual(prefetchCount, 1)
        model.seekBy(seconds: model.duration - model.currentTime - 0.2)
        try await wait { model.currentEpisodeIndex == 2 && !model.isLoading && model.currentTime > 0.5 }
        XCTAssertEqual(model.plan?.quality, 360)
        let foregroundCount = try await calls(foreground, episode: 2)
        XCTAssertEqual(foregroundCount, 1)
        XCTAssertNil(model.errorMessage)
    }

    func testFailedPreloadDoesNotPollEveryProgressTick() async throws {
        let (foreground, _) = try await repository(mode: "normal")
        let (prefetch, _) = try await repository(mode: "denied")
        let model = try model(foreground: foreground, preloading: prefetch)
        defer { model.onDisappear() }
        await model.preparePlayback(episodeIndex: 1)
        try await wait { !model.isLoading && model.currentTime > 0.5 }
        model.seekBy(seconds: 3.5 - model.currentTime)
        try await Task.sleep(nanoseconds: 5_500_000_000)
        let prefetchCount = try await calls(prefetch, episode: 2)
        XCTAssertEqual(prefetchCount, 1)
        model.seekBy(seconds: model.duration - model.currentTime - 0.2)
        try await wait { model.currentEpisodeIndex == 2 && !model.isLoading && model.currentTime > 0.5 }
        XCTAssertNil(model.errorMessage)
    }

    func testSlowPreloadCannotBlockForegroundTransition() async throws {
        let (foreground, _) = try await repository(mode: "normal")
        let (prefetch, _) = try await repository(mode: "slow")
        let model = try model(foreground: foreground, preloading: prefetch)
        defer { model.onDisappear() }
        await model.preparePlayback(episodeIndex: 1)
        try await wait { !model.isLoading && model.currentTime > 0.5 }
        model.seekBy(seconds: 4 - model.currentTime)
        try await Task.sleep(nanoseconds: 700_000_000)
        let start = Date()
        await model.nextEpisode()
        try await wait { !model.isLoading && model.currentTime > 0.2 }
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
        XCTAssertEqual(model.currentEpisodeIndex, 2)
        XCTAssertEqual(model.plan?.quality, 360)
        try await Task.sleep(nanoseconds: 2_000_000_000)
        XCTAssertEqual(model.currentEpisodeIndex, 2)
        XCTAssertEqual(model.plan?.quality, 360)
    }

    func testNextEpisodeRecoveryDoesNotReusePreviousEpisodePosition() async throws {
        let (foreground, _) = try await repository(mode: "retry")
        let (prefetch, _) = try await repository(mode: "denied")
        let model = try model(foreground: foreground, preloading: prefetch)
        defer { model.onDisappear() }
        await model.preparePlayback(episodeIndex: 1)
        try await wait { !model.isLoading && model.currentTime > 0.5 }
        model.seekBy(seconds: model.duration - model.currentTime - 0.2)
        try await wait { model.currentEpisodeIndex == 2 && !model.isLoading && model.currentTime > 0.5 }
        XCTAssertLessThan(model.currentTime, 3)
        XCTAssertNil(model.errorMessage)
        let requests = try await calls(foreground, episode: 2)
        XCTAssertEqual(requests, 2)
    }

    func testTransientOutageRecoversAfterServerHasTimeToRecover() async throws {
        let (repository, _) = try await repository(mode: "transientWindow")
        let recorder = SourceDiagnostics()
        let model = try model(foreground: repository, preloading: repository, diagnostics: recorder)
        defer { model.onDisappear() }
        let start = Date()
        await model.preparePlayback(episodeIndex: 1)
        try await wait { !model.isLoading && model.currentTime > 0.5 }
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(start), 3)
        XCTAssertNil(model.errorMessage)
        let count = try await calls(repository, episode: 1)
        XCTAssertEqual(count, 4)
        XCTAssertEqual(recorder.entries.filter { $0.stage == "播放恢复 第1集" }.count, 3)
        print("THL_TRANSIENT_RECOVERY outageSeconds=3 automatic=true manualRetry=false")
    }

    func testStablePlaybackRestoresRecoveryBudgetAndPreservesPosition() async throws {
        let (repository, _) = try await repository(mode: "normal", long: true)
        let recorder = SourceDiagnostics()
        let model = try model(foreground: repository, preloading: repository, diagnostics: recorder)
        defer { model.onDisappear() }
        await model.preparePlayback(episodeIndex: 1)
        try await wait { !model.isLoading && model.currentTime > 0.5 }
        for burst in 0..<2 {
            for _ in 0..<3 {
                let item = try XCTUnwrap(model.player?.currentItem)
                let position = model.currentTime
                NotificationCenter.default.post(name: .AVPlayerItemFailedToPlayToEndTime, object: item, userInfo: [AVPlayerItemFailedToPlayToEndTimeErrorKey: URLError(.networkConnectionLost)])
                try await wait { model.player?.currentItem !== item && !model.isLoading && model.currentTime > position + 0.2 }
                XCTAssertEqual(model.currentEpisodeIndex, 1)
                XCTAssertNil(model.errorMessage)
            }
            if burst == 0 {
                let position = model.currentTime
                try await wait(seconds: 15) { model.currentTime > position + 10.5 }
            }
        }
        let recoveries = recorder.entries.filter { $0.stage == "播放恢复 第1集" }
        XCTAssertEqual(recoveries.count, 6)
        XCTAssertTrue(recoveries[3].sessionStatus.contains("恢复=1，"))
        XCTAssertTrue(recoveries.allSatisfy { $0.errorCode == "MEDIA_NETWORK_1005" })
        print("THL_STABLE_RECOVERY interruptions=6 twoBursts=true progressPreserved=true automatic=true")
    }

    func testEmptyStreamRetainsMediaFailureCode() async throws {
        let recorder = SourceDiagnostics()
        let (_, bridge) = try await repository(mode: "error", recorder: recorder)
        do {
            _ = try await bridge.request(action: "resolve", payload: ["source": "synthetic", "drama": ["id": "synthetic:series"], "index": 5, "chapter": ["url": "5"]])
            XCTFail("Expected media denial")
        } catch {
            XCTAssertEqual((error as NSError).userInfo["diagnosticCode"] as? String, "MEDIA_HTTP_403")
            XCTAssertTrue(error.localizedDescription.contains("MEDIA_HTTP_403"))
        }
        XCTAssertEqual(recorder.entries.last?.errorCode, "MEDIA_HTTP_403")
        XCTAssertEqual(recorder.entries.last?.stage, "播放取流 第5集")
    }

    func testSeamlessTransitionCapturesFrameAndPreservesPlayerAcrossSwitch() async throws {
        let (foreground, _) = try await repository(mode: "normal", long: true)
        let model = try model(foreground: foreground, preloading: foreground)
        defer { model.onDisappear() }
        await model.preparePlayback(episodeIndex: 1)
        try await wait { model.currentTime > 0.5 && model.isPlaying }

        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let hostWindow = scene?.windows.first
        let fallbackWindow = hostWindow == nil ? UIWindow(frame: CGRect(x: 0, y: 0, width: 640, height: 360)) : nil
        fallbackWindow?.isHidden = false
        let window = try XCTUnwrap(hostWindow ?? fallbackWindow)
        let container = AVPlayerContainerView(frame: window.bounds)
        container.managesPlayback = false
        window.addSubview(container)
        container.layoutIfNeeded()
        defer {
            container.cleanup()
            container.removeFromSuperview()
            fallbackWindow?.isHidden = true
        }
        container.player = model.player
        try await wait { container.playerLayer?.isReadyForDisplay == true }
        try await Task.sleep(nanoseconds: 200_000_000)

        var playerBecameNil = false
        var itemBecameNilDuringSwitch = false
        var transitionNotifications = 0
        var snapshotCapturedSynchronously = false
        let token = NotificationCenter.default.addObserver(
            forName: AVPlayerContainerView.willTransitionNotification,
            object: nil,
            queue: nil
        ) { _ in
            transitionNotifications += 1
            if container.hasTransitionSnapshot { snapshotCapturedSynchronously = true }
        }
        defer { NotificationCenter.default.removeObserver(token) }

        let initialItem = model.player?.currentItem
        let switchTask = Task {
            await model.selectEpisode(number: 2)
        }
        try await wait {
            if model.player == nil { playerBecameNil = true }
            if model.player?.currentItem == nil { itemBecameNilDuringSwitch = true }
            return transitionNotifications >= 1
        }
        await switchTask.value
        try await wait {
            if model.player == nil { playerBecameNil = true }
            return model.currentEpisodeIndex == 2 && model.player?.currentItem !== initialItem && model.currentTime > 0.3 && !container.hasTransitionSnapshot
        }
        XCTAssertTrue(snapshotCapturedSynchronously)
        XCTAssertFalse(playerBecameNil)
        XCTAssertFalse(itemBecameNilDuringSwitch)
        XCTAssertFalse(model.isSeamlessTransitioning)

        let nextDrama = Drama(id: "synthetic:next", source: "synthetic", sourceId: "next", title: "合成推荐第二部")
        let nextEpisodes = [Episode(id: "1", title: "第1集", number: 1, raw: try JSONSerialization.data(withJSONObject: ["url": "1"]))]
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["THL_SYNTHETIC_VIDEO"])
        let url = URL(fileURLWithPath: path)
        VideoCacheManager.shared.preload(asset: AVURLAsset(url: url), for: url.absoluteString, namespace: "feed")
        let preloadedPlan = PlaybackPlan(url: url.absoluteString, quality: 480, expiresAt: Int64(Date().addingTimeInterval(60).timeIntervalSince1970 * 1000))

        let previousFeedPlayer = try XCTUnwrap(model.player)
        snapshotCapturedSynchronously = false
        await model.switchFeedDrama(drama: nextDrama, allEpisodes: nextEpisodes, initialEpisodeIndex: 1, initialPosition: 0, preloadedPlan: preloadedPlan)
        container.player = model.player
        XCTAssertTrue(snapshotCapturedSynchronously)
        XCTAssertNotNil(model.player)
        XCTAssertTrue(model.player !== previousFeedPlayer)
        try await wait { !container.hasTransitionSnapshot && model.currentTime > 0.2 && model.isPlaying }
        XCTAssertFalse(model.isSeamlessTransitioning)

        let (slowRepo, _) = try await repository(mode: "slowSecond", long: true)
        let slowModel = try self.model(foreground: slowRepo, preloading: slowRepo)
        defer { slowModel.onDisappear() }
        await slowModel.preparePlayback(episodeIndex: 1)
        try await wait { slowModel.currentTime > 0.5 && slowModel.isPlaying }
        container.player = slowModel.player
        try await wait { container.playerLayer?.isReadyForDisplay == true }
        let slowTask = Task { await slowModel.selectEpisode(number: 2) }
        try await wait { container.hasTransitionSnapshot && slowModel.isSeamlessTransitioning }
        XCTAssertNotNil(slowModel.player)
        XCTAssertNotNil(slowModel.player?.currentItem)
        await slowTask.value
        try await wait { slowModel.currentEpisodeIndex == 2 && slowModel.currentTime > 0.2 && !container.hasTransitionSnapshot }
        XCTAssertFalse(slowModel.isSeamlessTransitioning)
    }
}

private final class OfficialModelFailureProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var blockLegacyBatch = false
    private static var blocked = 0
    private static var missingModel = false
    private static var blockedWeb = 0
    private static var blockedRegistration = 0
    static func configure(blockLegacyBatch: Bool, missingModel: Bool = false) { lock.lock();defer { lock.unlock() };self.blockLegacyBatch = blockLegacyBatch;self.missingModel = missingModel;blocked = 0;blockedWeb = 0;blockedRegistration = 0 }
    static var registrationCount: Int { lock.lock();defer { lock.unlock() };return blockedRegistration }
    static var webCount: Int { lock.lock();defer { lock.unlock() };return blockedWeb }
    static var count: Int { lock.lock();defer { lock.unlock() };return blocked }
    override class func canInit(with request: URLRequest) -> Bool {
        lock.lock();defer { lock.unlock() }
        if request.url?.path.contains("/service/2/device_register") == true { return true }
        if request.url?.host == "hongguoduanju.com" { return true }
        guard let url = request.url else { return false }
        if url.host == "reading.snssdk.com" && url.path == "/reading/bookapi/video_tab/multi_video_model/v" { return true }
        return blockLegacyBatch && url.host == "api5-normal-sinfonlineb.fqnovel.com" && url.path == "/novel/player/multi_video_model/v1"
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        Self.lock.lock()
        let registration = request.url?.path.contains("/service/2/device_register") == true
        if registration {
            Self.blockedRegistration += 1
            Self.lock.unlock()
            client?.urlProtocol(self, didFailWithError: URLError(.cancelled))
            return
        }
        let web = request.url?.host == "hongguoduanju.com"
        if web { Self.blockedWeb += 1 } else { Self.blocked += 1 }
        let missing = Self.missingModel
        Self.lock.unlock()
        let body = missing ? Data("{\"code\":0,\"data\":{}}".utf8) : Data()
        if web {
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: [:])!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json", "Content-Length": String(body.count), "x-tt-logid": "synthetic-primary-empty"])!, cacheStoragePolicy: .notAllowed)
        if !body.isEmpty { client?.urlProtocol(self, didLoad: body) }
        client?.urlProtocolDidFinishLoading(self)
    }
}

private final class OnceUnavailablePlaybackProfile: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var attempts: Int { lock.withLock { count } }
    func load() throws -> HongguoApkProfile? {
        let attempt = lock.withLock { count += 1; return count }
        if attempt == 1 { throw HongguoProfileStorageError.unavailable(-25308) }
        return try HongguoPlaybackProfileVault.load()
    }
}

@MainActor
final class DanmakuRenderingTests: XCTestCase {
    private func rgba(_ image: UIImage) throws -> [UInt8] {
        let cg = try XCTUnwrap(image.cgImage)
        let context = try XCTUnwrap(CGContext(data: nil, width: cg.width, height: cg.height,
            bitsPerComponent: 8, bytesPerRow: cg.width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        return Array(UnsafeBufferPointer(start: bytes, count: cg.width * cg.height * 4))
    }

    func testOutlinedTextPreservesSolidWhiteFillAcrossSizesAndScales() throws {
        let text = "弹幕清晰白字 Aa123"
        for size: CGFloat in [22, 26, 34] {
            let font = UIFont.boldSystemFont(ofSize: size)
            let width = (text as NSString).size(withAttributes: [.font: font]).width + 16
            for scale: CGFloat in [1, 2] {
                let image = TVDanmakuView.renderText(text, fontSize: size, width: width, scale: scale)
                XCTAssertEqual(image.renderingMode, .alwaysOriginal)
                XCTAssertEqual(image.scale, scale)
                let format = UIGraphicsImageRendererFormat()
                format.scale = scale; format.preferredRange = .standard
                let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
                let reference = renderer.image { _ in
                    NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: UIColor.white])
                        .draw(at: CGPoint(x: 8, y: 4))
                }
                let pixels = try rgba(image), plain = try rgba(reference)
                var white = 0, retained = 0, outerBlack = 0
                for index in stride(from: 0, to: plain.count, by: 4) {
                    if plain[index] >= 245 && plain[index + 3] >= 245 {
                        white += 1
                        if pixels[index] >= 240 && pixels[index + 1] >= 240 && pixels[index + 2] >= 240 { retained += 1 }
                    }
                    if plain[index + 3] < 10 && pixels[index + 3] > 200 && pixels[index] < 10 { outerBlack += 1 }
                }
                XCTAssertGreaterThan(white, 100)
                XCTAssertGreaterThan(outerBlack, 100)
                let ratio = Double(retained) / Double(max(white, 1))
                XCTAssertGreaterThan(ratio, 0.98)
                print("THL_DANMAKU_STYLE size=\(size) scale=\(scale) whiteFillPreserved=\(ratio) outsideBlackPixels=\(outerBlack)")
                if size == 26 && scale == 2 {
                    for (name, color) in [("dark", UIColor.black), ("light", UIColor.white), ("colored", UIColor.systemOrange)] {
                        let comparison = UIGraphicsImageRenderer(size: CGSize(width: image.size.width + 32, height: image.size.height * 2 + 48), format: format).image { context in
                            color.setFill(); context.fill(CGRect(x: 0, y: 0, width: image.size.width + 32, height: image.size.height * 2 + 48))
                            image.draw(at: CGPoint(x: 16, y: 12))
                            image.draw(at: CGPoint(x: 16, y: image.size.height + 24), blendMode: .normal, alpha: 0.75)
                        }
                        let attachment = XCTAttachment(image: comparison)
                        attachment.name = "danmaku-style-\(name)-opacity-1-and-075"
                        attachment.lifetime = .keepAlways; add(attachment)
                    }
                }
            }
        }
    }

    func testRenderedTextMovesContinuouslyAndFreezesWhilePaused() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let previous = scene.windows.first { $0.isKeyWindow }
        let window = UIWindow(windowScene: scene)
        let items = [DanmakuItem(id: "render", text: "弹幕连续移动验证", timeMs: 1000)]
        func content(moving: Bool, items: [DanmakuItem]) -> some View {
            TVDanmakuView(danmakus: items, position: 3, anchor: Date(), rate: 1, moving: moving)
                .foregroundStyle(.red).background(Color.black).ignoresSafeArea()
        }
        let host = UIHostingController(rootView: content(moving: true, items: items))
        window.rootViewController = host
        window.windowLevel = .alert + 1
        window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKey() }
        func capture(_ name: String) throws -> (Double, Int) {
            let image = UIGraphicsImageRenderer(size: window.bounds.size).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            let attachment = XCTAttachment(image: image)
            attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
            let cg = try XCTUnwrap(image.cgImage)
            let w = cg.width, h = cg.height
            var pixels = [UInt8](repeating: 0, count: w * h * 4)
            let context = try XCTUnwrap(CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8,
                bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            var total = 0.0, count = 0
            for y in 0..<h {
                for x in 0..<w {
                    let offset = (y * w + x) * 4
                    if pixels[offset] > 210 && pixels[offset + 1] > 210 && pixels[offset + 2] > 210 {
                        total += Double(x); count += 1
                    }
                }
            }
            return (count > 0 ? total / Double(count) / image.scale : 0, count)
        }
        try await Task.sleep(nanoseconds: 150_000_000)
        let first = try capture("moving-first")
        try await Task.sleep(nanoseconds: 220_000_000)
        let second = try capture("moving-second")
        XCTAssertGreaterThan(first.1, 100)
        XCTAssertGreaterThan(second.1, 100)
        XCTAssertGreaterThan(first.0 - second.0, 20)
        host.rootView = content(moving: false, items: items)
        try await Task.sleep(nanoseconds: 150_000_000)
        let paused = try capture("paused-first")
        try await Task.sleep(nanoseconds: 550_000_000)
        let still = try capture("paused-second")
        XCTAssertGreaterThan(paused.1, 100)
        XCTAssertEqual(still.0, paused.0, accuracy: 1)
        host.rootView = content(moving: false, items: [])
        try await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(try capture("cleared").1, 0)
        print("THL_DANMAKU_RENDER pixels=\(first.1) movement=\(first.0-second.0) pauseDrift=\(abs(still.0-paused.0)) cleared=true")
    }
}

// MARK: - 视频控制默认播放速率测试类
@MainActor
final class PlaybackRateSettingsTests: XCTestCase {
    // 1. 验证 LocalStore 默认播放速率的初始默认值、更新持久化与边界防御
    func testDefaultPlaybackRatePersistenceAndValidation() {
        let suiteName = "PlaybackRateSettingsTests_\(UUID().uuidString)"
        let testDefaults = UserDefaults(suiteName: suiteName)!
        defer { testDefaults.removePersistentDomain(forName: suiteName) }

        let store = LocalStore(defaults: testDefaults, cloudUpload: { _ in })

        // 默认应当为 1.0 标准速率
        XCTAssertEqual(store.defaultPlaybackRate, 1.0, accuracy: 0.001)

        // 设置为 1.5 倍速
        store.setDefaultPlaybackRate(1.5)
        XCTAssertEqual(store.defaultPlaybackRate, 1.5, accuracy: 0.001)

        // 重新从存储中读取，验证持久化生效
        let reloadedStore = LocalStore(defaults: testDefaults, cloudUpload: { _ in })
        XCTAssertEqual(reloadedStore.defaultPlaybackRate, 1.5, accuracy: 0.001)

        // 设置为 1.25 倍速
        store.setDefaultPlaybackRate(1.25)
        XCTAssertEqual(store.defaultPlaybackRate, 1.25, accuracy: 0.001)

        // 越界值防护：小于 0.5 或大于 3.0 的非法值应当被拒绝，保持当前值不变
        store.setDefaultPlaybackRate(-1.0)
        XCTAssertEqual(store.defaultPlaybackRate, 1.25, accuracy: 0.001)

        store.setDefaultPlaybackRate(5.0)
        XCTAssertEqual(store.defaultPlaybackRate, 1.25, accuracy: 0.001)
    }

    // 2. 验证 PlayerViewModel 初始化时自动应用 LocalStore 中的默认播放速率
    func testPlayerViewModelAppliesDefaultPlaybackRateOnInit() {
        let suiteName = "PlaybackRateSettingsTests_\(UUID().uuidString)"
        let testDefaults = UserDefaults(suiteName: suiteName)!
        defer { testDefaults.removePersistentDomain(forName: suiteName) }

        let drama = Drama(id: "rate_test_drama", source: "hongguo", title: "倍速测试剧", cover: "", episodes: 10)
        let episodes = (1...10).map { Episode(id: "ep_\($0)", title: "第\($0)集", number: $0) }

        let store = LocalStore(defaults: testDefaults, cloudUpload: { _ in })
        store.setDefaultPlaybackRate(1.5)

        // 实例化播放器，验证 playbackRate 自动使用 1.5
        let vm = PlayerViewModel(
            drama: drama,
            allEpisodes: episodes,
            initialEpisodeIndex: 1,
            store: store
        )
        XCTAssertEqual(Double(vm.playbackRate), 1.5, accuracy: 0.001, "播放器初始化应自动继承设置中的默认倍速 1.5x")

        // 播放中临时切换为 2.0x
        vm.setRate(2.0)
        XCTAssertEqual(Double(vm.playbackRate), 2.0, accuracy: 0.001, "播放中临时切倍速应生效")

        // 全局默认倍速依然应当是 1.5x
        XCTAssertEqual(store.defaultPlaybackRate, 1.5, accuracy: 0.001, "临时切倍速不应覆盖全局设置")

        // 当用户将默认速率改为 1.25 时，新进入的播放器应为 1.25
        store.setDefaultPlaybackRate(1.25)
        let vm2 = PlayerViewModel(
            drama: drama,
            allEpisodes: episodes,
            initialEpisodeIndex: 1,
            store: store
        )
        XCTAssertEqual(Double(vm2.playbackRate), 1.25, accuracy: 0.001, "重新进入视频后应采用最新配置的 1.25x 速率")
    }

    // 3. 验证 SettingsCategory 包含「视频控制」且位置与信息完整
    func testSettingsCategoryPlaybackConfiguration() {
        let all = SettingsCategory.allCases
        XCTAssertTrue(all.contains(.playback), "设置分类必须包含 .playback 视频控制")

        let playbackCat = SettingsCategory.playback
        XCTAssertEqual(playbackCat.title, "视频控制")
        XCTAssertFalse(playbackCat.subtitle.isEmpty)
        XCTAssertFalse(playbackCat.icon.isEmpty)

        // 验证排在站源管理之后，为高频操作项
        if let sourcesIndex = all.firstIndex(of: .sources),
           let playbackIndex = all.firstIndex(of: .playback) {
            XCTAssertEqual(playbackIndex, sourcesIndex + 1, "视频控制应紧随站源管理之后排列")
        }
    }
}

// MARK: - 暂停后秒控恢复与缓冲防抖测试
@MainActor
final class PauseResumePlaybackTests: XCTestCase {
    private final class SpyAVPlayer: AVPlayer {
        var playCalls = 0
        var pauseCalls = 0
        var playImmediatelyRates: [Float] = []

        override func play() {
            playCalls += 1
            super.play()
        }

        override func pause() {
            pauseCalls += 1
            super.pause()
        }

        override func playImmediately(atRate rate: Float) {
            playImmediatelyRates.append(rate)
            super.playImmediately(atRate: rate)
        }
    }

    func testTogglePlayPauseUsesPlayImmediatelyAndDebouncesTransientBuffering() async throws {
        let suiteName = "PauseResumePlaybackTests_\(UUID().uuidString)"
        let testDefaults = UserDefaults(suiteName: suiteName)!
        defer { testDefaults.removePersistentDomain(forName: suiteName) }

        let store = LocalStore(defaults: testDefaults, cloudUpload: { _ in })
        store.setDefaultPlaybackRate(1.5)
        let drama = Drama(id: "pause_resume_test", source: "hongguo", title: "秒控恢复测试剧", cover: "", episodes: 2)
        let episodes = (1...2).map { Episode(id: "ep_\($0)", title: "第\($0)集", number: $0) }

        let vm = PlayerViewModel(drama: drama, allEpisodes: episodes, initialEpisodeIndex: 1, store: store)
        defer { vm.onDisappear() }

        let spy = SpyAVPlayer()
        vm.player = spy
        vm.isLoading = false
        XCTAssertTrue(vm.wantsPlayback)

        // 暂停：应当调用 pause，且清空缓冲状态
        vm.togglePlayPause()
        XCTAssertFalse(vm.wantsPlayback)
        XCTAssertEqual(spy.pauseCalls, 1)
        XCTAssertFalse(vm.isBuffering)

        // 暂停期间即使上报缓冲状态，也不应弹出缓冲提示
        vm.applyObservedBuffering(true, debounceNanoseconds: 40_000_000)
        try await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertFalse(vm.isBuffering)

        // 超过防抖节流间隔后立即恢复播放：仅走 playImmediately，绝不再调 play()
        try await Task.sleep(nanoseconds: 320_000_000)
        vm.togglePlayPause()
        XCTAssertTrue(vm.wantsPlayback)
        XCTAssertEqual(spy.playCalls, 0, "恢复播放只能使用 playImmediately，不可紧跟 play() 重置等待队列")
        XCTAssertEqual(spy.playImmediatelyRates, [1.5])

        // 恢复瞬间的短暂缓冲窗口内不闪烁“正在缓冲”
        vm.applyObservedBuffering(true, debounceNanoseconds: 120_000_000)
        XCTAssertFalse(vm.isBuffering)
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertFalse(vm.isBuffering)

        // 若在防抖窗口内完成同步恢复，后续不会补发缓冲遮罩
        vm.applyObservedBuffering(false, debounceNanoseconds: 120_000_000)
        try await Task.sleep(nanoseconds: 140_000_000)
        XCTAssertFalse(vm.isBuffering)

        // 若确实持续缓冲超过防抖阈值，则正常展示；暂停后立刻清除
        vm.applyObservedBuffering(true, debounceNanoseconds: 60_000_000)
        try await Task.sleep(nanoseconds: 120_000_000)
        XCTAssertTrue(vm.isBuffering)

        try await Task.sleep(nanoseconds: 250_000_000)
        vm.togglePlayPause()
        XCTAssertFalse(vm.wantsPlayback)
        XCTAssertFalse(vm.isBuffering)
    }

    func testRemoteCoordinatorCachesAudioSessionConfiguration() async {
        let coordinator = PlayerRemoteCommandCoordinator()
        XCTAssertFalse(coordinator.isAudioSessionConfigured)
        await coordinator.configureAudioSession()
        XCTAssertTrue(coordinator.isAudioSessionConfigured)
        coordinator.teardown()
        XCTAssertFalse(coordinator.isAudioSessionConfigured)
    }
}

// MARK: - 下一集提前预缓冲与零 Loading 无缝连播测试
@MainActor
final class PrefetchSeamlessPlaybackTests: XCTestCase {
    private var tempDirs: [URL] = []

    override func tearDown() {
        tempDirs.forEach { try? FileManager.default.removeItem(at: $0) }
        tempDirs = []
        super.tearDown()
    }

    private func writeSyntheticMP4(durationSeconds: Double = 2.0) async throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("PrefetchTest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        tempDirs.append(dir)
        let outputURL = dir.appendingPathComponent("clip.mp4")

        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        let width = 64
        let height = 64
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height
            ]
        )
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        let fps: Int32 = 15
        let totalFrames = Int(durationSeconds * Double(fps))
        var frameIndex = 0
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let queue = DispatchQueue(label: "PrefetchTest.VideoWriter")
            input.requestMediaDataWhenReady(on: queue) {
                while input.isReadyForMoreMediaData {
                    if frameIndex >= totalFrames {
                        input.markAsFinished()
                        continuation.resume()
                        return
                    }
                    var pb: CVPixelBuffer?
                    CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, nil, &pb)
                    if let pb {
                        adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(frameIndex), timescale: fps))
                    }
                    frameIndex += 1
                }
            }
        }
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
        return outputURL
    }

    func testPrefetchWarmsSilentPlayerAndAutoAdvanceNextEpisodeHasNoLoading() async throws {
        let ep1URL = try await writeSyntheticMP4(durationSeconds: 2.4)
        let ep2URL = try await writeSyntheticMP4(durationSeconds: 2.0)

        let bridgeDir = FileManager.default.temporaryDirectory.appendingPathComponent("PrefetchBridge_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: bridgeDir, withIntermediateDirectories: true)
        tempDirs.append(bridgeDir)

        let encoded1 = String(decoding: try JSONSerialization.data(withJSONObject: ep1URL.absoluteString, options: .fragmentsAllowed), as: UTF8.self)
        let encoded2 = String(decoding: try JSONSerialization.data(withJSONObject: ep2URL.absoluteString, options: .fragmentsAllowed), as: UTF8.self)
        let script = """
        const meta={id:'prefetch_synth',name:'PrefetchSynth',version:'1.0.0'};
        const spider={
          play:async function(flag,id){
            return {url:(id==='2'?\(encoded2):\(encoded1)),quality:720,expiresAt:Date.now()+60000};
          }
        };
        """
        let bridge = NativeBridge(baseDirectory: bridgeDir, diagnosticContext: "预缓冲无缝连播测试", persistentDeviceSession: false)
        _ = try await bridge.request(action: "jsSource.saveAndLoad", payload: ["fileName": "prefetch_synth.js", "script": script])
        let repo = NativeRepository(bridge: bridge, playbackBridge: bridge)

        let suiteName = "PrefetchSeamlessTests_\(UUID().uuidString)"
        let testDefaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { testDefaults.removePersistentDomain(forName: suiteName) }
        let store = LocalStore(defaults: testDefaults, cloudUpload: { _ in })

        let drama = Drama(id: "prefetch_synth:d1", source: "prefetch_synth", sourceId: "d1", title: "预加载测试剧", episodes: 2)
        let raw1 = try JSONSerialization.data(withJSONObject: ["url": "1"])
        let raw2 = try JSONSerialization.data(withJSONObject: ["url": "2"])
        let episodes = [
            Episode(id: "1", title: "第1集", number: 1, raw: raw1),
            Episode(id: "2", title: "第2集", number: 2, raw: raw2)
        ]

        let vm = PlayerViewModel(
            drama: drama,
            allEpisodes: episodes,
            initialEpisodeIndex: 1,
            repository: repo,
            preloadingRepository: repo,
            store: store
        )
        defer { vm.onDisappear() }

        await vm.preparePlayback(episodeIndex: 1)

        // 等待第1集起播并播放过1.5秒，且自动完成第2集衔接切换（中间不得因为第2集消费预热而进入 isLoading=true）
        let deadline1 = Date().addingTimeInterval(12)
        var switchedToEp2 = false
        var observedLoadingDuringEp2Switch = false
        while Date() < deadline1 {
            if vm.currentEpisodeIndex == 2 {
                switchedToEp2 = true
                if vm.isLoading { observedLoadingDuringEp2Switch = true }
                if vm.isPlaying && vm.currentTime > 0.15 {
                    break
                }
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }

        XCTAssertTrue(switchedToEp2, "第1集播完后应自动连播第2集")
        XCTAssertFalse(observedLoadingDuringEp2Switch, "消费提前预热的下一集播放器时不应弹出 isLoading 遮罩")
        XCTAssertFalse(vm.isLoading)
        XCTAssertEqual(vm.currentEpisodeIndex, 2)
        let activePlayer = try XCTUnwrap(vm.player)
        XCTAssertFalse(activePlayer.isMuted, "切入第2集后预热播放器必须取消静音")
        XCTAssertEqual(activePlayer.volume, 1.0, accuracy: 0.01)
    }

    func testPrefetchCoordinatorClearsUnusedWarmPlayerResources() async throws {
        let epURL = try await writeSyntheticMP4(durationSeconds: 1.0)
        let bridgeDir = FileManager.default.temporaryDirectory.appendingPathComponent("PrefetchClear_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: bridgeDir, withIntermediateDirectories: true)
        tempDirs.append(bridgeDir)
        let encoded = String(decoding: try JSONSerialization.data(withJSONObject: epURL.absoluteString, options: .fragmentsAllowed), as: UTF8.self)
        let script = """
        const meta={id:'prefetch_clear',name:'PrefetchClear',version:'1.0.0'};
        const spider={play:async function(){return {url:\(encoded),quality:480,expiresAt:Date.now()+60000};}};
        """
        let bridge = NativeBridge(baseDirectory: bridgeDir, diagnosticContext: "预加载清理测试", persistentDeviceSession: false)
        _ = try await bridge.request(action: "jsSource.saveAndLoad", payload: ["fileName": "prefetch_clear.js", "script": script])
        let repo = NativeRepository(bridge: bridge, playbackBridge: bridge)

        let coordinator = PlayerPrefetchCoordinator(preloadingRepository: repo)
        let drama = Drama(id: "prefetch_clear:d1", source: "prefetch_clear", sourceId: "d1", title: "清理测试剧", episodes: 2)
        let ep2 = Episode(id: "2", title: "第2集", number: 2, raw: try JSONSerialization.data(withJSONObject: ["url": "2"]))

        coordinator.prefetchNextEpisode(nextEpisodeNumber: 2, allEpisodes: [ep2], drama: drama, requestedQuality: 0, playbackRate: 1.0, generation: 1)

        let deadline = Date().addingTimeInterval(6)
        while coordinator.preloadedEpisode == nil && Date() < deadline {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        let preloaded = try XCTUnwrap(coordinator.preloadedEpisode)
        let warmPlayer = try XCTUnwrap(preloaded.player)
        XCTAssertTrue(warmPlayer.isMuted)
        XCTAssertEqual(warmPlayer.volume, 0.0, accuracy: 0.001)
        XCTAssertNotNil(warmPlayer.currentItem)

        // 清晰度不匹配不可消费
        XCTAssertNil(coordinator.consumePreloaded(for: 2, dramaId: drama.id, requestedQuality: 1080, currentDecryptedURL: nil))

        // 清理必须同步卸载 warmPlayer 上的 currentItem
        coordinator.clearPreloaded(currentDecryptedURL: nil)
        XCTAssertNil(coordinator.preloadedEpisode)
        XCTAssertNil(warmPlayer.currentItem)
    }
}

// MARK: - 遥控器轻触 Select 区域行为设置与唤醒交互测试
@MainActor
final class RemoteTouchBehaviorTests: XCTestCase {
    func testRemoteTouchBehaviorPersistenceAndDefault() {
        let suiteName = "RemoteTouchBehaviorTests_\(UUID().uuidString)"
        let testDefaults = UserDefaults(suiteName: suiteName)!
        defer { testDefaults.removePersistentDomain(forName: suiteName) }

        let store = LocalStore(defaults: testDefaults, cloudUpload: { _ in })
        // 默认必须为轻触直接弹出控制器
        XCTAssertEqual(store.remoteTouchBehavior, .showControls)

        // 切换到轻触控制播放器进度并持久化校验
        store.setRemoteTouchBehavior(.controlProgress)
        XCTAssertEqual(store.remoteTouchBehavior, .controlProgress)

        let reloaded = LocalStore(defaults: testDefaults, cloudUpload: { _ in })
        XCTAssertEqual(reloaded.remoteTouchBehavior, .controlProgress)

        // 切回弹出控制器
        store.setRemoteTouchBehavior(.showControls)
        XCTAssertEqual(store.remoteTouchBehavior, .showControls)
    }

    func testTouchCapturingViewCanBecomeFocusedAndSeparatesTouchTapFromPhysicalSelect() {
        let view = TVTouchCapturingView(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        XCTAssertTrue(view.canBecomeFocused, "唤醒区必须可聚焦以接收遥控器 indirect 轻触事件")
        XCTAssertTrue(view.isAccessibilityElement)
        XCTAssertEqual(view.accessibilityIdentifier, "player.wake")
        XCTAssertTrue(view.accessibilityTraits.contains(.button))

        var touchTapCount = 0
        var selectPressCount = 0
        view.onTouchTap = { touchTapCount += 1 }
        view.onSelect = { selectPressCount += 1 }

        // 1. 纯轻触识别回调
        view.handleIndirectTouchTap()
        XCTAssertEqual(touchTapCount, 1)
        XCTAssertEqual(selectPressCount, 0)

        // 2. 物理按下 Select 后，防抖窗口内不重复触发轻触回调
        view.handleSelectPress()
        view.handleIndirectTouchTap()
        XCTAssertEqual(selectPressCount, 1)
        XCTAssertEqual(touchTapCount, 1)
    }

    func testWakeAreaHostingExposesPlayerWakeFocusTargetAndDispatchesBySetting() async throws {
        let suiteName = "WakeFocusTest_\(UUID().uuidString)"
        let testDefaults = UserDefaults(suiteName: suiteName)!
        defer { testDefaults.removePersistentDomain(forName: suiteName) }
        let store = LocalStore(defaults: testDefaults, cloudUpload: { _ in })

        var touchTaps = 0
        let host = UIHostingController(rootView: TVPlayerWakeAreaView(
            playbackAccessibilityValue: "测试剧 · 第 1 集 · 播放中",
            onQuickSeek: { _ in },
            onPanBegan: {},
            onPanChanged: { _ in },
            onPanEnded: {},
            onUpCommand: {},
            onDownCommand: {},
            onSelect: {},
            onTouchTap: { touchTaps += 1 },
            onMenu: {},
            onMoveCommand: { _ in }
        ))
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let hostWindow = scene?.windows.first
        let fallbackWindow = hostWindow == nil ? UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080)) : nil
        fallbackWindow?.isHidden = false
        let window = try XCTUnwrap(hostWindow ?? fallbackWindow)
        host.view.frame = window.bounds
        window.addSubview(host.view)
        defer {
            host.view.removeFromSuperview()
            fallbackWindow?.isHidden = true
        }
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        try await Task.sleep(nanoseconds: 100_000_000)

        func findTouchView(in root: UIView) -> TVTouchCapturingView? {
            if let v = root as? TVTouchCapturingView { return v }
            for sub in root.subviews {
                if let found = findTouchView(in: sub) { return found }
            }
            return nil
        }

        let capturing = try XCTUnwrap(findTouchView(in: host.view))
        XCTAssertEqual(capturing.accessibilityIdentifier, "player.wake")
        XCTAssertTrue(capturing.canBecomeFocused)
        capturing.handleIndirectTouchTap()
        XCTAssertEqual(touchTaps, 1)
        XCTAssertEqual(store.remoteTouchBehavior, .showControls)
    }
}

@MainActor
final class DrawerEventIsolationTests: XCTestCase {
    func testAllDrawersBlockWakeAreaAndPictureInteractionCommands() {
        let suiteName = "DrawerIsolation_\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = LocalStore(defaults: defaults, cloudUpload: { _ in })
        let drama = Drama(id: "d1", title: "测试短剧")
        let episodes = [
            Episode(id: "e1", title: "第 1 集", number: 1),
            Episode(id: "e2", title: "第 2 集", number: 2),
        ]
        let model = PlayerViewModel(
            drama: drama,
            allEpisodes: episodes,
            initialShowControls: false,
            store: store
        )
        defer { model.onDisappear() }

        // 无浮层且控制栏隐藏时允许底层唤醒与画面快捷键
        XCTAssertFalse(model.isAnyDrawerVisible)
        XCTAssertTrue(model.shouldShowWakeArea(isInteractive: true, isShowingInPiP: false))
        XCTAssertTrue(model.canHandlePictureMoveCommand(isInteractive: true, isSwitchingFeed: false))
        XCTAssertTrue(model.canHandlePicturePanGesture())
        XCTAssertTrue(model.canHandlePicturePlayPauseCommand())

        let drawerToggles: [(String, (Bool) -> Void)] = [
            ("episode", { model.isEpisodeDrawerVisible = $0 }),
            ("comment", { model.isCommentDrawerVisible = $0 }),
            ("danmaku", { model.isDanmakuSettingsVisible = $0 }),
            ("speed", { model.isSpeedSheetVisible = $0 }),
            ("quality", { model.isQualitySheetVisible = $0 }),
        ]

        for (name, toggle) in drawerToggles {
            for controlsVisible in [false, true] {
                model.isControlsVisible = controlsVisible
                toggle(true)

                XCTAssertTrue(model.isAnyDrawerVisible, "\(name) drawer should activate isAnyDrawerVisible")
                XCTAssertFalse(model.shouldShowWakeArea(isInteractive: true, isShowingInPiP: false), "\(name) drawer must suppress wake area (controlsVisible=\(controlsVisible))")
                XCTAssertFalse(model.shouldShowControlsOverlay(isShowingInPiP: false), "\(name) drawer must hide controls overlay focus tree")
                model.errorMessage = "播放失败"
                XCTAssertFalse(model.shouldShowErrorOverlay, "\(name) drawer must suppress error overlay focus stealing")
                model.errorMessage = nil
                XCTAssertFalse(model.canHandlePictureMoveCommand(isInteractive: true, isSwitchingFeed: false), "\(name) drawer must block picture move command")
                XCTAssertFalse(model.canHandlePicturePanGesture(), "\(name) drawer must block picture pan scrubbing")
                XCTAssertFalse(model.canHandlePicturePlayPauseCommand(), "\(name) drawer must block picture play/pause command")

                toggle(false)
                XCTAssertFalse(model.isAnyDrawerVisible, "\(name) drawer should clear after closing")
            }
        }

        // 所有浮层关闭且控制栏隐藏后恢复正常
        model.isControlsVisible = false
        XCTAssertTrue(model.shouldShowWakeArea(isInteractive: true, isShowingInPiP: false))
        XCTAssertTrue(model.canHandlePictureMoveCommand(isInteractive: true, isSwitchingFeed: false))
        XCTAssertTrue(model.canHandlePicturePanGesture())
        XCTAssertTrue(model.canHandlePicturePlayPauseCommand())
    }

    func testPlayerViewWithInitialCommentOrEpisodeDrawerNeverMountsWakeArea() async throws {
        let drama = Drama(id: "d-host", title: "测试短剧")
        let episodes = [Episode(id: "e1", title: "第 1 集", number: 1)]

        func findTouchView(in root: UIView) -> TVTouchCapturingView? {
            if let v = root as? TVTouchCapturingView { return v }
            for sub in root.subviews {
                if let found = findTouchView(in: sub) { return found }
            }
            return nil
        }

        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let hostWindow = scene?.windows.first
        let fallbackWindow = hostWindow == nil ? UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080)) : nil
        fallbackWindow?.isHidden = false
        let window = try XCTUnwrap(hostWindow ?? fallbackWindow)
        defer { fallbackWindow?.isHidden = true }

        // 1. 评论抽屉初始开启时不挂载唤醒区
        let commentHost = UIHostingController(rootView: TVPlayerView(
            drama: drama,
            episodes: episodes,
            initialShowControls: false,
            initialShowCommentDrawer: true
        ))
        commentHost.view.frame = window.bounds
        window.addSubview(commentHost.view)
        commentHost.view.setNeedsLayout()
        commentHost.view.layoutIfNeeded()
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertNil(findTouchView(in: commentHost.view), "打开评论浮层时绝不能挂载 TVTouchCapturingView")
        commentHost.view.removeFromSuperview()

        // 2. 选集抽屉初始开启时不挂载唤醒区
        let episodeHost = UIHostingController(rootView: TVPlayerView(
            drama: drama,
            episodes: episodes,
            initialShowControls: false,
            initialShowDrawer: true
        ))
        episodeHost.view.frame = window.bounds
        window.addSubview(episodeHost.view)
        episodeHost.view.setNeedsLayout()
        episodeHost.view.layoutIfNeeded()
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertNil(findTouchView(in: episodeHost.view), "打开选集浮层时绝不能挂载 TVTouchCapturingView")
        episodeHost.view.removeFromSuperview()

        // 3. 无任何浮层且控制栏隐藏时正常挂载唤醒区
        let cleanHost = UIHostingController(rootView: TVPlayerView(
            drama: drama,
            episodes: episodes,
            initialShowControls: false
        ))
        cleanHost.view.frame = window.bounds
        window.addSubview(cleanHost.view)
        cleanHost.view.setNeedsLayout()
        cleanHost.view.layoutIfNeeded()
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertNotNil(findTouchView(in: cleanHost.view), "无浮层且无控制栏时应挂载 TVTouchCapturingView")
        cleanHost.view.removeFromSuperview()
    }
}

@MainActor
final class PlayerClockSettingsAndOverlayTests: XCTestCase {
    func testShowPlayerClockPersistenceAndDefault() throws {
        let suiteName = "PlayerClockSettings_\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = LocalStore(defaults: defaults, cloudUpload: { _ in })
        XCTAssertFalse(store.showPlayerClock)

        store.setShowPlayerClock(true)
        XCTAssertTrue(store.showPlayerClock)

        let reloadedEnabled = LocalStore(defaults: defaults, cloudUpload: { _ in })
        XCTAssertTrue(reloadedEnabled.showPlayerClock)

        reloadedEnabled.setShowPlayerClock(false)
        let reloadedDisabled = LocalStore(defaults: defaults, cloudUpload: { _ in })
        XCTAssertFalse(reloadedDisabled.showPlayerClock)
    }

    func testClockOverlayFormatsHourAndMinuteIn24HourFormat() throws {
        var calendar = Calendar(identifier: .gregorian)
        let timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 8 * 3600))
        calendar.timeZone = timeZone

        let morning = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 9, minute: 5, second: 42)))
        let afternoon = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 13, minute: 35, second: 8)))
        let night = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 23, minute: 59, second: 59)))

        XCTAssertEqual(TVPlayerClockOverlay.formattedTime(for: morning, timeZone: timeZone), "09:05")
        XCTAssertEqual(TVPlayerClockOverlay.formattedTime(for: afternoon, timeZone: timeZone), "13:35")
        XCTAssertEqual(TVPlayerClockOverlay.formattedTime(for: night, timeZone: timeZone), "23:59")
    }

    func testPlayerViewRendersClockOnlyWhenEnabledAcrossControlsVisibility() throws {
        XCTAssertFalse(
            TVPlayerView.shouldDisplayPlayerClock(showPlayerClock: false, isShowingInPiP: false),
            "默认关闭时不显示播放器顶部时钟"
        )
        XCTAssertFalse(
            TVPlayerView.shouldDisplayPlayerClock(showPlayerClock: true, isShowingInPiP: true),
            "画中画替代界面下隐藏播放器顶部时钟"
        )
        XCTAssertTrue(
            TVPlayerView.shouldDisplayPlayerClock(showPlayerClock: true, isShowingInPiP: false),
            "开启选项后正常观影期间应显示播放器顶部时钟"
        )

        var calendar = Calendar(identifier: .gregorian)
        let timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 8 * 3600))
        calendar.timeZone = timeZone
        let sampleDate = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 13, minute: 52)))

        let content = TVPlayerClockOverlay(fixedDate: sampleDate)
            .frame(width: 1920, height: 1080)
            .background(Color.black)
        let renderer = ImageRenderer(content: content)
        renderer.scale = 1.0
        let cgImage = try XCTUnwrap(renderer.cgImage)
        let data = try XCTUnwrap(cgImage.dataProvider?.data)
        let ptr = try XCTUnwrap(CFDataGetBytePtr(data))
        let width = cgImage.width
        let height = cgImage.height
        let bytesPerRow = cgImage.bytesPerRow
        let bytesPerPixel = max(4, cgImage.bitsPerPixel / 8)

        func countBrightPixels(xRange: Range<Int>, yRange: Range<Int>) -> Int {
            var count = 0
            for y in yRange where y >= 0 && y < height {
                for x in xRange where x >= 0 && x < width {
                    let offset = y * bytesPerRow + x * bytesPerPixel
                    if ptr[offset] > 180 && ptr[offset + 1] > 180 && ptr[offset + 2] > 180 {
                        count += 1
                    }
                }
            }
            return count
        }

        let topCenterBright = countBrightPixels(xRange: (width / 2 - 160)..<(width / 2 + 160), yRange: 20..<140)
        let centerScreenBright = countBrightPixels(xRange: (width / 2 - 160)..<(width / 2 + 160), yRange: 400..<700)
        XCTAssertGreaterThan(topCenterBright, 80, "时钟文本必须渲染在顶部中间区域")
        XCTAssertEqual(centerScreenBright, 0, "时钟不应出现在画面中央")
    }
}

@MainActor
final class SourceResetPromptTests: XCTestCase {
    func testSettingsNavigationCoordinatorSourceResetLifecycle() {
        let coordinator = SettingsNavigationCoordinator()
        XCTAssertNil(coordinator.latestRequest)

        #if !THL_APPSTORE_NO_BUILTIN_SOURCE
        coordinator.openSourceReset()
        let req = coordinator.latestRequest
        XCTAssertNotNil(req)
        XCTAssertEqual(req?.category, .sources)
        XCTAssertEqual(req?.focusTarget, .resetOfficial)
        XCTAssertFalse((req?.notice ?? "").isEmpty)

        coordinator.consumeRequest(id: UUID())
        XCTAssertNotNil(coordinator.latestRequest)

        if let id = req?.id {
            coordinator.consumeRequest(id: id)
        }
        XCTAssertNil(coordinator.latestRequest)
        #else
        coordinator.open(category: .sources)
        let req = coordinator.latestRequest
        XCTAssertEqual(req?.category, .sources)
        XCTAssertNil(req?.focusTarget)
        if let id = req?.id {
            coordinator.consumeRequest(id: id)
        }
        XCTAssertNil(coordinator.latestRequest)
        #endif
    }

    func testMissingSourceConfigurationDoesNotRetryOrPromptReset() {
        let code = "SOURCE_CONFIGURATION_MISSING"
        let diagnostics = SourceDiagnostics()
        let failure = JSDramaParserService(diagnostics: diagnostics).playbackFailure(
            code: code, message: "", episode: 1, httpTrace: HttpTraceHolder(),
            successfulPlaybackResolves: 0, lastSuccessfulPlaybackAt: nil
        )
        XCTAssertEqual(diagnostics.entries.last?.category, .configuration)
        XCTAssertTrue(failure.localizedDescription.contains("缺少播放配置"))
        let coordinator = PlayerRecoveryCoordinator(diagnostics: diagnostics)
        var stopped = false
        coordinator.requestRecovery(
            reason: failure.localizedDescription, error: failure,
            drama: Drama(id: "d1", source: "hongguo", title: "测试剧", cover: "", episodes: 1),
            episodeIndex: 1, currentTime: 0, planURL: nil,
            onRetry: { _, _ in XCTFail("不应重试") },
            onExceeded: { message, errorCode in
                stopped = true
                XCTAssertEqual(errorCode, code)
                XCTAssertFalse(message.contains("重试后"))
            }
        )
        XCTAssertTrue(stopped)
        XCTAssertEqual(coordinator.recoveryAttempts, 0)
        XCTAssertFalse(PlayerViewModel.shouldPromptSourceReset(errorCode: code, dramaSource: "hongguo", activeSourceId: "hongguo"))
        XCTAssertNotNil(PlaybackRetryPolicy.delay(code: "EMPTY_RESPONSE", attempt: 1))
    }

    func testPlayerRecoveryCoordinatorPassesDiagnosticCodeOnExceeded() {
        let coordinator = PlayerRecoveryCoordinator()
        let drama = Drama(id: "d1", source: "hongguo", title: "测试剧", cover: "", episodes: 1)
        let error = NSError(
            domain: "CatPawOpen.Playback",
            code: -2,
            userInfo: [
                NSLocalizedDescriptionKey: "接口返回空数据",
                "diagnosticCode": "EMPTY_RESPONSE"
            ]
        )
        coordinator.recoveryAttempts = 2

        var capturedMessage: String?
        var capturedCode: String?
        coordinator.requestRecovery(
            reason: error.localizedDescription,
            code: "",
            error: error,
            drama: drama,
            episodeIndex: 1,
            currentTime: 0,
            planURL: nil,
            onRetry: { _, _ in },
            onExceeded: { message, code in
                capturedMessage = message
                capturedCode = code
            }
        )

        XCTAssertNotNil(capturedMessage)
        XCTAssertEqual(capturedCode, "EMPTY_RESPONSE")
    }

    func testPlayerViewModelShouldPromptSourceResetOnlyForOfficialEmptyResponse() {
        #if THL_APPSTORE_NO_BUILTIN_SOURCE
        XCTAssertFalse(PlayerViewModel.shouldPromptSourceReset(errorCode: "EMPTY_RESPONSE", dramaSource: "hongguo", activeSourceId: "hongguo"))
        #else
        XCTAssertTrue(PlayerViewModel.shouldPromptSourceReset(errorCode: "EMPTY_RESPONSE", dramaSource: "hongguo", activeSourceId: "hongguo"))
        XCTAssertTrue(PlayerViewModel.shouldPromptSourceReset(errorCode: "EMPTY_RESPONSE", dramaSource: "", activeSourceId: "hongguo"))
        XCTAssertTrue(PlayerViewModel.shouldPromptSourceReset(errorCode: "EMPTY_RESPONSE", dramaSource: "", activeSourceId: ""))
        XCTAssertFalse(PlayerViewModel.shouldPromptSourceReset(errorCode: "EMPTY_RESPONSE", dramaSource: "custom_src", activeSourceId: "hongguo"))
        XCTAssertFalse(PlayerViewModel.shouldPromptSourceReset(errorCode: "EMPTY_RESPONSE", dramaSource: "", activeSourceId: "custom_src"))
        XCTAssertFalse(PlayerViewModel.shouldPromptSourceReset(errorCode: "TIMEOUT", dramaSource: "hongguo", activeSourceId: "hongguo"))
        XCTAssertFalse(PlayerViewModel.shouldPromptSourceReset(errorCode: nil, dramaSource: "hongguo", activeSourceId: "hongguo"))
        #endif
    }

    func testPlayerViewModelEmptyResponseFlagAfterExceededRecovery() {
        let suite = "THLRedLook.QA.ResetFlag." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = LocalStore(defaults: defaults, cloudUpload: { _ in })

        let officialDrama = Drama(id: "d_official", source: "hongguo", title: "官方剧", cover: "", episodes: 1)
        let officialModel = PlayerViewModel(drama: officialDrama, allEpisodes: [], store: store)
        defer { officialModel.onDisappear() }

        let nonRetryable = NSError(
            domain: "CatPawOpen.Playback",
            code: -2,
            userInfo: [NSLocalizedDescriptionKey: "配置不可用", "diagnosticCode": "LOCAL_PROFILE_MISSING"]
        )
        officialModel.requestRecovery(reason: nonRetryable.localizedDescription, error: nonRetryable)
        XCTAssertEqual(officialModel.errorCode, "LOCAL_PROFILE_MISSING")
        XCTAssertFalse(officialModel.shouldPromptSourceReset)
    }
}
