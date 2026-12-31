import XCTest
import JavaScriptCore
@testable import THLRedLookFramework

final class DownloadJobStoreTests: XCTestCase {
    private func fixture() throws -> (UserDefaults, URL) {
        let name = "THLRedLook.QA.DownloadMetadata." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        addTeardownBlock {
            defaults.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: root)
        }
        return (defaults, root)
    }

    private func jobs(_ count: Int) -> [DownloadJob] {
        let drama = Drama(id: "synthetic:storage", title: "合成下载存储", description: String(repeating: "a", count: 800))
        return (1...count).map {
            DownloadJob(id: "fixture-\($0)", drama: drama, episode: Episode(id: "\($0)", title: "\($0)", number: $0), state: "completed", bytes: 1024, total: 1024, progress: 1, quality: 1080, localPath: "/synthetic/\($0).mp4")
        }
    }

    func testLargeLegacyDownloadListMigratesWithoutChangingLibraryOrSession() throws {
        let (defaults, root) = try fixture()
        let original = jobs(539)
        let data = try JSONEncoder().encode(original)
        XCTAssertGreaterThan(data.count, 512_000)
        XCTAssertLessThan(data.count, 950_000)
        let history = Data("retained-history-and-progress".utf8)
        defaults.set(history, forKey: "zgj_tv_history")
        defaults.set(["favorite": "watching"], forKey: "zgj_tv_follows")
        defaults.set("synthetic-session", forKey: "thl_tv_hongguo_device_session")
        defaults.set(data, forKey: DownloadJobStore.legacyKey)
        let file = root.appendingPathComponent("metadata/jobs.json")
        try DownloadJobStore(defaults: defaults, fileURL: file).migrateLegacyJobs()
        XCTAssertNil(defaults.object(forKey: DownloadJobStore.legacyKey))
        XCTAssertEqual(try Data(contentsOf: file), data)
        XCTAssertEqual(defaults.data(forKey: "zgj_tv_history"), history)
        XCTAssertEqual(defaults.dictionary(forKey: "zgj_tv_follows") as? [String: String], ["favorite": "watching"])
        XCTAssertEqual(defaults.string(forKey: "thl_tv_hongguo_device_session"), "synthetic-session")
        let restarted = DownloadJobStore(defaults: defaults, fileURL: file)
        try restarted.migrateLegacyJobs()
        XCTAssertEqual(try restarted.load(), original)
    }

    func testDownloadRecordsOverOneMegabyteStayOutOfPreferences() throws {
        let (defaults, root) = try fixture()
        let file = root.appendingPathComponent("jobs.json")
        let original = jobs(1_500)
        XCTAssertGreaterThan(try JSONEncoder().encode(original).count, 1_048_576)
        try DownloadJobStore(defaults: defaults, fileURL: file).save(original)
        XCTAssertNil(defaults.object(forKey: DownloadJobStore.legacyKey))
        XCTAssertEqual(try DownloadJobStore(defaults: defaults, fileURL: file).load(), original)
    }

    func testFailedMigrationLeavesLegacyRecordsIntact() throws {
        let (defaults, root) = try fixture()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let blocker = root.appendingPathComponent("not-a-directory")
        try Data([1]).write(to: blocker)
        let data = try JSONEncoder().encode(jobs(1))
        defaults.set(data, forKey: DownloadJobStore.legacyKey)
        let store = DownloadJobStore(defaults: defaults, fileURL: blocker.appendingPathComponent("jobs.json"))
        XCTAssertThrowsError(try store.migrateLegacyJobs())
        XCTAssertEqual(defaults.data(forKey: DownloadJobStore.legacyKey), data)
    }
}

@MainActor
final class LocalLibraryTests: XCTestCase {
    private func storage() throws -> (UserDefaults, String) {
        let name = "THLRedLook.QA.Library." + UUID().uuidString
        return (try XCTUnwrap(UserDefaults(suiteName: name)), name)
    }

    func testOfficialSourceUpgradeRefreshesMetadataAndRuntimeIdentity() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let sources = root.appendingPathComponent("sources")
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        let old = "const meta={id:'hongguo',name:'stale',version:'old-cache'};const spider={play:function(){return {url:''}}};"
        try old.write(to: sources.appendingPathComponent("hongguo.js"), atomically: true, encoding: .utf8)
        let recorder = SourceDiagnostics()
        let bridge = NativeBridge(baseDirectory: root, diagnostics: recorder, diagnosticContext: "升级验证", persistentDeviceSession: false)
        let response = try await bridge.request(action: "jsSource.identity", payload: [:])
        XCTAssertEqual(response["sha256"] as? String, SourceDiagnostics.sourceHash)
        XCTAssertEqual(response["runtimeReady"] as? Bool, true)
        XCTAssertEqual(SourceDiagnostics.sourceManifest["sha256"], SourceDiagnostics.sourceHash)
        XCTAssertFalse(SourceDiagnostics.sourceManifest["sourceCommit"]?.isEmpty ?? true)
        let listing = try await bridge.request(action: "jsSource.list", payload: [:])
        let official = (listing["items"] as? [[String: Any]])?.first { $0["id"] as? String == "hongguo" }
        XCTAssertEqual(official?["version"] as? String, SourceDiagnostics.sourceManifest["sourceVersion"])
        XCTAssertEqual(official?["sha256"] as? String, SourceDiagnostics.sourceHash)
        XCTAssertEqual(try String(contentsOf: sources.appendingPathComponent("hongguo.js"), encoding: .utf8), BuiltInHongguoJSContent)
        XCTAssertEqual(recorder.sourceRuntimeStatus, "运行 JS 与本包一致")
        XCTAssertTrue(recorder.report.contains(SourceDiagnostics.sourceHash))
        print("THL_SOURCE_IDENTITY staleCacheReplaced=true metadataFresh=true runtimeMatchesBundle=true source=\(SourceDiagnostics.sourceHash)")
    }

    func testOfficialSourceStillLoadsWhenSourceCacheCannotBeWritten() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("blocked cache directory".utf8).write(to: root.appendingPathComponent("sources"))
        let bridge = NativeBridge(baseDirectory: root, persistentDeviceSession: false)
        let identity = try await bridge.request(action: "jsSource.identity", payload: [:])
        XCTAssertEqual(identity["sha256"] as? String, SourceDiagnostics.sourceHash)
        XCTAssertEqual(identity["runtimeReady"] as? Bool, true)
    }

    func testNewerImportedOfficialSourceSurvivesScanAndBridgeRestart() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = MemoryPlaybackProfile()
        let recorder = SourceDiagnostics()
        let bridge = NativeBridge(baseDirectory: root, diagnostics: recorder, persistentDeviceSession: false,
                                  playbackProfileLoader: { try cache.load() })
        func script(_ version: String) -> String {
            "var count=0; var spider={meta:{id:'hongguo',name:'合成导入源',version:'\(version)'},play:async function(){return {url:'https://stream.fixture.invalid/imported-'+(++count)+'.mp4',quality:1080,qualities:[1080]}}};"
        }
        _ = try await bridge.request(action: "jsSource.saveAndLoad", payload: ["script": script("9999.0.0-dev.2"), "fileName": "hongguo.js"])
        let newer = script("9999.0.0-dev.10")
        _ = try await bridge.request(action: "jsSource.saveAndLoad", payload: ["script": newer, "fileName": "hongguo-update.js"])
        let hash = SourceDiagnostics.fingerprint(newer)
        let identity = try await bridge.request(action: "jsSource.identity", payload: [:])
        XCTAssertEqual(identity["sha256"] as? String, hash)
        XCTAssertEqual(identity["origin"] as? String, "imported")
        XCTAssertEqual(identity["version"] as? String, "9999.0.0-dev.10")
        XCTAssertEqual(identity["sourceCommit"] as? String, "")
        XCTAssertEqual(recorder.sourceRuntimeStatus, "已加载导入的更新版 JS")
        let payload: [String: Any] = ["source": "hongguo", "drama": ["id": "hongguo:7345678901234567000", "source": "hongguo"], "index": 1]
        let first = try await bridge.request(action: "resolve", payload: payload)
        XCTAssertTrue((first["url"] as? String)?.contains("imported-1.mp4") == true)
        _ = try await bridge.request(action: "jsSource.scan", payload: [:])
        let second = try await bridge.request(action: "resolve", payload: payload)
        XCTAssertTrue((second["url"] as? String)?.contains("imported-2.mp4") == true)
        let restarted = NativeBridge(baseDirectory: root, persistentDeviceSession: false, playbackProfileLoader: { try cache.load() })
        let restartedIdentity = try await restarted.request(action: "jsSource.identity", payload: [:])
        XCTAssertEqual(restartedIdentity["sha256"] as? String, hash)
        let afterRestart = try await restarted.request(action: "resolve", payload: payload)
        XCTAssertTrue((afterRestart["url"] as? String)?.contains("imported-1.mp4") == true)
        XCTAssertEqual(cache.readCount, 0)
    }


    func testBuiltInSigningIgnoresLegacyConfigurationAcrossBridges() async throws {
        let previousConfiguration = THLRedLookSDK.configuration
        defer { THLRedLookSDK.configure(previousConfiguration) }
        let syntheticId = Data(repeating: 0x11, count: 9).base64EncodedString()
        let syntheticMaterial = Data(repeating: 0x22, count: 32).base64EncodedString()
        THLRedLookSDK.configure(
            THLRedLookConfiguration(
                trustedHongguoScriptSHA256s: [SourceDiagnostics.fingerprint(BuiltInHongguoJSContent)],
                signingConfigProvider: { (id: syntheticId, material: syntheticMaterial) }
            )
        )
        let (defaults, name) = try storage()
        defer { defaults.removePersistentDomain(forName: name) }
        let guest = #"{"device_id":"7345678901234567100","iid":"7345678901234567200"}"#
        defaults.set(guest, forKey: "thl_tv_hongguo_device_session")
        defaults.set(Date().timeIntervalSince1970, forKey: "thl_tv_hongguo_guest_created_at")
        let profile = MemoryPlaybackProfile()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [LocalProfileDetailProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        LocalProfileDetailProtocol.reset()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let bridges = ["播放", "下一集", "推荐", "弹幕"].enumerated().map { index, context in
            NativeBridge(baseDirectory: root.appendingPathComponent(String(index)), httpSession: session,
                         diagnostics: SourceDiagnostics(), diagnosticContext: context, deviceDefaults: defaults,
                         playbackProfileLoader: { try profile.load() }, playbackProfileRevision: { profile.revision }, accountSnapshot: { (nil, 0) })
        }
        let payload: [String: Any] = ["source": "hongguo", "drama": ["id": "hongguo:7345678901234567000"]]
        for bridge in bridges {
            let value = try await bridge.request(action: "detail", payload: payload)
            XCTAssertEqual((value["episodes"] as? [[String: Any]])?.count, 1)
        }
        XCTAssertEqual(LocalProfileDetailProtocol.requestCount, 4)
        XCTAssertEqual(profile.readCount, 0)
        for _ in 0..<2 {
            profile.replace(with: HongguoApkProfile(appVersion: "7.4.3.32", sdkVersion: "v04.10.03-ml-android",
                                                   configuration: "unused-legacy-configuration", importedAt: Date()))
            for bridge in bridges {
                let result = try await bridge.request(action: "detail", payload: payload)
                XCTAssertEqual((result["episodes"] as? [[String: Any]])?.count, 1)
                _ = try await bridge.request(action: "detail", payload: payload)
            }
        }
        XCTAssertEqual(profile.readCount, 0)
        XCTAssertEqual(LocalProfileDetailProtocol.requestCount, 4)
        profile.replace(with: nil)
        for bridge in bridges {
            let value = try await bridge.request(action: "detail", payload: payload)
            XCTAssertEqual((value["episodes"] as? [[String: Any]])?.count, 1)
        }
        XCTAssertEqual(profile.readCount, 0)
        XCTAssertEqual(LocalProfileDetailProtocol.requestCount, 4)
        XCTAssertEqual(LocalProfileDetailProtocol.signatureVersions,
                       Array(repeating: UInt32(5), count: 4))
        XCTAssertEqual(LocalProfileDetailProtocol.unexpectedCount, 0)
        XCTAssertEqual(defaults.string(forKey: "thl_tv_hongguo_device_session"), guest)
        print("THL_BUILTIN_SIGNING independentBridges=4 legacyCacheReads=0 registrations=0 guestPreserved=true")
    }

    func testBuiltInSigningIgnoresUnreadableLegacyCache() async throws {
        let previousConfiguration = THLRedLookSDK.configuration
        defer { THLRedLookSDK.configure(previousConfiguration) }
        let syntheticId = Data(repeating: 0x11, count: 9).base64EncodedString()
        let syntheticMaterial = Data(repeating: 0x22, count: 32).base64EncodedString()
        THLRedLookSDK.configure(
            THLRedLookConfiguration(
                trustedHongguoScriptSHA256s: [SourceDiagnostics.fingerprint(BuiltInHongguoJSContent)],
                signingConfigProvider: { (id: syntheticId, material: syntheticMaterial) }
            )
        )
        let (defaults, name) = try storage()
        defer { defaults.removePersistentDomain(forName: name) }
        let guest = #"{"device_id":"7345678901234567100","iid":"7345678901234567200"}"#
        defaults.set(guest, forKey: "thl_tv_hongguo_device_session")
        defaults.set(Date().timeIntervalSince1970, forKey: "thl_tv_hongguo_guest_created_at")
        let profile = MemoryPlaybackProfile()
        let value = HongguoApkProfile(appVersion: "7.4.3.32", sdkVersion: "v04.10.03-ml-android",
                                    configuration: "unused-legacy-configuration", importedAt: Date())
        profile.replace(with: value)
        profile.failNextLoad(with: .unavailable(-25308))
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [LocalProfileDetailProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        LocalProfileDetailProtocol.reset()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let bridge = NativeBridge(baseDirectory: root, httpSession: session, diagnostics: SourceDiagnostics(), deviceDefaults: defaults,
                                  playbackProfileLoader: { try profile.load() }, playbackProfileRevision: { profile.revision }, accountSnapshot: { (nil, 0) })
        let payload: [String: Any] = ["source": "hongguo", "drama": ["id": "hongguo:7345678901234567000"]]
        _ = try await bridge.request(action: "detail", payload: payload)
        XCTAssertEqual(LocalProfileDetailProtocol.requestCount, 1)
        XCTAssertEqual(profile.readCount, 0)
        let another: [String: Any] = ["source": "hongguo", "drama": ["id": "hongguo:7345678901234567001"]]
        _ = try await bridge.request(action: "detail", payload: another)
        _ = try await bridge.request(action: "detail", payload: another)
        XCTAssertEqual(profile.readCount, 0)
        XCTAssertEqual(LocalProfileDetailProtocol.requestCount, 2)
        profile.replace(with: value)
        profile.failNextLoad(with: .invalidProfile)
        for _ in 0..<2 {
            _ = try await bridge.request(action: "detail", payload: payload)
        }
        XCTAssertEqual(profile.readCount, 0)
        XCTAssertEqual(LocalProfileDetailProtocol.requestCount, 2)
        profile.replace(with: value)
        _ = try await bridge.request(action: "detail", payload: payload)
        XCTAssertEqual(profile.readCount, 0)
        XCTAssertEqual(LocalProfileDetailProtocol.requestCount, 2)
        XCTAssertEqual(LocalProfileDetailProtocol.signatureVersions, [5, 5])
        XCTAssertEqual(LocalProfileDetailProtocol.unexpectedCount, 0)
        XCTAssertEqual(defaults.string(forKey: "thl_tv_hongguo_device_session"), guest)
        print("THL_BUILTIN_SIGNING unreadableLegacyCacheIgnored=true legacyCacheReads=0 runtimePreserved=true guestPreserved=true")
    }


    func testSourceRuntimeReportDetectsMismatchedOrFailedContext() {
        let recorder = SourceDiagnostics()
        recorder.registerSourceRuntime(context: "播放", script: BuiltInHongguoJSContent, ready: true)
        XCTAssertEqual(recorder.sourceRuntimeStatus, "运行 JS 与本包一致")
        recorder.registerSourceRuntime(context: "下一集", script: "stale", ready: true)
        XCTAssertTrue(recorder.sourceRuntimeStatus.contains("异常"))
        recorder.registerSourceRuntime(context: "下一集", script: BuiltInHongguoJSContent, ready: false)
        XCTAssertTrue(recorder.sourceRuntimeStatus.contains("异常"))
        XCTAssertTrue(recorder.report.contains("加载失败"))
    }

    func testFavoritesAreVisibleAndPersistWithoutMetadataLoss() throws {
        let (defaults, name) = try storage()
        defer { defaults.removePersistentDomain(forName: name) }
        let store = LocalStore(defaults: defaults)
        let drama = Drama(id: "test_local_favorite", title: "本地收藏验证", episodes: 80, tags: ["合成数据"])
        let detail = DetailViewModel(drama: drama, store: store)
        detail.toggleFavorite()
        XCTAssertEqual(store.followState(for: drama.id), .wishlist)
        let library = LibraryViewModel(store: store)
        XCTAssertEqual(library.selectedFollowFilter, .none)
        XCTAssertEqual(library.followedList.map(\.id), [drama.id])
        store.setFollowState(drama: Drama(id: drama.id, title: "短剧"), state: .watching)
        let restored = LocalStore(defaults: defaults)
        XCTAssertEqual(restored.followState(for: drama.id), .watching)
        XCTAssertEqual(restored.followedDramas.first?.title, drama.title)
        XCTAssertEqual(restored.followedDramas.first?.episodes, 80)
        restored.setFollowState(drama: drama, state: .none)
        XCTAssertTrue(LocalStore(defaults: defaults).followedDramas.isEmpty)
        print("THL_TV_LOCAL favorites=true persistence=true defaultAll=true metadata=true remove=true")
    }

    func testHistoryRejectsInvalidProgressAndClearsOnlySelectedSource() throws {
        let (defaults, name) = try storage()
        defer { defaults.removePersistentDomain(forName: name) }
        let store = LocalStore(defaults: defaults)
        let drama = Drama(id: "test_local_history", title: "本地历史验证", episodes: 80)
        let other = Drama(id: "test_local_other", source: "synthetic", title: "合成隔离记录")
        store.setFollowState(drama: drama, state: .wishlist)
        store.recordWatch(drama: drama, episode: 2, position: 37.5, duration: 120)
        for value in [Double.nan, .infinity, -1] {
            store.recordWatch(drama: drama, episode: 1, position: value, duration: 120)
        }
        store.recordWatch(drama: drama, episode: 1, position: 0, duration: .infinity)
        store.recordWatch(drama: drama, episode: 0, position: 0, duration: 120)
        var restored = LocalStore(defaults: defaults)
        XCTAssertEqual(restored.getWatchEntry(dramaId: drama.id)?.episode, 2)
        XCTAssertEqual(restored.getWatchEntry(dramaId: drama.id)?.position, 37.5)
        store.recordWatch(drama: Drama(id: drama.id, title: "短剧"), episode: 2, position: 150, duration: 120)
        store.recordWatch(drama: other, episode: 1, position: 10, duration: 60)
        restored = LocalStore(defaults: defaults)
        XCTAssertEqual(restored.getWatchEntry(dramaId: drama.id)?.position, 120)
        XCTAssertEqual(restored.getWatchEntry(dramaId: drama.id)?.drama.title, drama.title)
        XCTAssertEqual(restored.history.count, 2)
        restored.clearHistory(for: "HONGGUO")
        let cleared = LocalStore(defaults: defaults)
        XCTAssertEqual(cleared.history.map(\.drama.id), [other.id])
        XCTAssertEqual(cleared.followState(for: drama.id), .wishlist)
        XCTAssertEqual(cleared.followedDramas.count, 1)
        print("THL_TV_LOCAL history=true invalidProgressRejected=true sourceIsolation=true favoritesRetained=true")
    }

    func testDanmakuPreferencePersistsAcrossPlayerInstances() throws {
        let (defaults, name) = try storage()
        defer { defaults.removePersistentDomain(forName: name) }
        let store = LocalStore(defaults: defaults)
        let drama = Drama(id: "test_local_danmaku", title: "弹幕偏好验证")
        let first = PlayerViewModel(drama: drama, allEpisodes: [], store: store)
        first.toggleDanmaku()
        XCTAssertFalse(first.danmakuEnabled)
        first.onDisappear()
        let restored = LocalStore(defaults: defaults)
        let second = PlayerViewModel(drama: drama, allEpisodes: [], store: restored)
        defer { second.onDisappear() }
        XCTAssertFalse(second.danmakuEnabled)
        second.toggleDanmaku()
        XCTAssertTrue(LocalStore(defaults: defaults).danmakuEnabled)
        print("THL_TV_LOCAL danmakuPreference=true reload=true")
    }

    func testDanmakuStyleAutoSavesOnChange() throws {
        let (defaults, name) = try storage()
        defer { defaults.removePersistentDomain(forName: name) }
        let store = LocalStore(defaults: defaults)
        let drama = Drama(id: "test_local_danmaku_style", title: "弹幕样式自动保存验证")
        let player = PlayerViewModel(drama: drama, allEpisodes: [], store: store)
        defer { player.onDisappear() }

        player.setDanmakuFontSize(34.0)
        XCTAssertEqual(store.danmakuStyle.fontSize, 34.0)
        XCTAssertEqual(LocalStore(defaults: defaults).danmakuStyle.fontSize, 34.0)

        player.setDanmakuOpacity(0.5)
        XCTAssertEqual(store.danmakuStyle.opacity, 0.5)
        XCTAssertEqual(LocalStore(defaults: defaults).danmakuStyle.opacity, 0.5)

        player.setDanmakuLaneCount(8)
        XCTAssertEqual(store.danmakuStyle.laneCount, 8)
        XCTAssertEqual(LocalStore(defaults: defaults).danmakuStyle.laneCount, 8)

        player.danmakuEnabled = false
        XCTAssertFalse(store.danmakuEnabled)
        XCTAssertFalse(LocalStore(defaults: defaults).danmakuEnabled)

        player.danmakuEnabled = true
        XCTAssertTrue(store.danmakuEnabled)
        XCTAssertTrue(LocalStore(defaults: defaults).danmakuEnabled)
    }
    func testInactivePlayerRestoresLatestHistoryAfterDetailPlayback() throws {
        let (defaults, name) = try storage()
        defer { defaults.removePersistentDomain(forName: name) }
        let store = LocalStore(defaults: defaults)
        let drama = Drama(id: "test_feed_resume_latest", title: "推荐历史恢复")
        let model = PlayerViewModel(drama: drama, allEpisodes: [], initialEpisodeIndex: 1, initialPosition: 10, store: store)
        store.recordWatch(drama: drama, episode: 4, position: 42, duration: 90)
        model.restoreSavedProgress()
        XCTAssertEqual(model.currentEpisodeIndex, 4)
        XCTAssertEqual(model.currentTime, 42)
        XCTAssertEqual(model.duration, 90)
        model.onDisappear()
        let restored = LocalStore(defaults: defaults).getWatchEntry(dramaId: drama.id)
        XCTAssertEqual(restored?.episode, 4)
        XCTAssertEqual(restored?.position, 42)
    }

    func testLiveSourceDiagnosticsContainsRegistrationAndSafeReport() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HONGGUO_LIVE"] == "1")
        XCTAssertEqual(ProcessInfo.processInfo.environment["DISABLE_REMOTE_IMAGES"], "1")
        let store = LocalStore.shared
        let history = store.history
        let favorites = store.followedDramas
        let follows = store.follows
        let recorder = SourceDiagnostics.shared
        recorder.clear()
        await SourceDiagnosticRunner.shared.run()
        XCTAssertTrue(SourceDiagnosticRunner.shared.result.contains("检测完成"))
        let registration = try XCTUnwrap(recorder.entries.first { $0.stage == "游客注册" })
        XCTAssertEqual(registration.host, "log.snssdk.com")
        XCTAssertEqual(registration.status, 200)
        XCTAssertFalse(registration.failed)
        XCTAssertTrue(recorder.entries.contains { $0.stage == "搜索" && $0.status == 200 })
        XCTAssertTrue(recorder.entries.contains { $0.stage == "搜索分页" })
        XCTAssertTrue(recorder.entries.contains { $0.stage == "详情" && $0.status == 200 })
        for value in [recorder.report, recorder.qrText] {
            XCTAssertFalse(value.contains("device_id="))
            XCTAssertFalse(value.contains("x-medusa"))
            XCTAssertFalse(value.contains("device_token"))
            XCTAssertFalse(value.contains("_rticket="))
        }
        XCTAssertLessThanOrEqual(recorder.qrText.utf8.count, 2300)
        XCTAssertEqual(store.history, history)
        XCTAssertEqual(store.followedDramas, favorites)
        XCTAssertEqual(store.follows, follows)
        print("THL_TV_DIAGNOSTICS_CAPTURE registration=true search=true pagination=true detail=true privateDataExcluded=true libraryUnchanged=true")
    }

    func testLiveRepeatedSourceDiagnostics() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HONGGUO_LIVE"] == "1")
        XCTAssertEqual(ProcessInfo.processInfo.environment["DISABLE_REMOTE_IMAGES"], "1")
        for iteration in 1...6 {
            await SourceDiagnosticRunner.shared.run()
            let value = SourceDiagnosticRunner.shared.result
            print("THL_REPEATED_DIAGNOSTIC iteration=\(iteration) result=\(value)")
            XCTAssertTrue(value.contains("检测完成"), value)
            try await Task.sleep(nanoseconds: 1_000_000_000)
        }
    }

    func testSourceDiagnosticsCategoryClassificationAndDetailedReport() async throws {
        // 1. 验证各种常见故障的分类精准度
        // DNS 解析错误
        let dnsErr = NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotFindHost, userInfo: nil)
        let (dnsCat, dnsReason, dnsAdvice) = SourceDiagnostics.classify(error: dnsErr, httpStatus: nil, body: nil, isJS: false)
        XCTAssertEqual(dnsCat, .dnsError)
        XCTAssertTrue(dnsReason.contains("DNS 解析失败"))
        XCTAssertTrue(dnsAdvice.contains("DNS"))

        // 断网未连接
        let offlineErr = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet, userInfo: nil)
        let (offCat, offReason, offAdvice) = SourceDiagnostics.classify(error: offlineErr, httpStatus: nil, body: nil, isJS: false)
        XCTAssertEqual(offCat, .networkOffline)
        XCTAssertTrue(offReason.contains("网络未连接"))
        XCTAssertTrue(offAdvice.contains("Wi-Fi"))

        // 网络超时
        let timeoutErr = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut, userInfo: nil)
        let (toCat, toReason, toAdvice) = SourceDiagnostics.classify(error: timeoutErr, httpStatus: nil, body: nil, isJS: false)
        XCTAssertEqual(toCat, .networkTimeout)
        XCTAssertTrue(toReason.contains("网络请求超时"))
        XCTAssertTrue(toAdvice.contains("超时") || toAdvice.contains("直连"))

        // TLS 证书错误
        let tlsErr = NSError(domain: NSURLErrorDomain, code: -1202, userInfo: nil)
        let (tlsCat, tlsReason, tlsAdvice) = SourceDiagnostics.classify(error: tlsErr, httpStatus: nil, body: nil, isJS: false)
        XCTAssertEqual(tlsCat, .tlsError)
        XCTAssertTrue(tlsReason.contains("证书错误") || tlsReason.contains("TLS"))
        XCTAssertTrue(tlsAdvice.contains("证书") || tlsAdvice.contains("系统日期"))

        // JS 引擎报错
        let jsErr = NSError(domain: "JavaScriptCore", code: 1, userInfo: [NSLocalizedDescriptionKey: "ReferenceError: Can't find variable: spider"])
        let (jsCat, jsReason, jsAdvice) = SourceDiagnostics.classify(error: jsErr, httpStatus: nil, body: nil, isJS: true)
        XCTAssertEqual(jsCat, .jsError)
        XCTAssertTrue(jsReason.contains("JS 执行报错"))
        XCTAssertTrue(jsAdvice.contains("Spider 脚本") || jsAdvice.contains("JS"))

        // HTTP 403 / 429 业务拒绝
        let (http403Cat, http403Reason, http403Advice) = SourceDiagnostics.classify(error: nil, httpStatus: 403, body: nil, isJS: false)
        XCTAssertEqual(http403Cat, .businessRejected)
        XCTAssertTrue(http403Reason.contains("403"))
        XCTAssertTrue(http403Advice.contains("防封安全间隔") || http403Advice.contains("防盗链"))

        let (http429Cat, http429Reason, _) = SourceDiagnostics.classify(error: nil, httpStatus: 429, body: nil, isJS: false)
        XCTAssertEqual(http429Cat, .businessRejected)
        XCTAssertTrue(http429Reason.contains("429"))

        // 2. 验证详细诊断报告结构
        let recorder = SourceDiagnostics()
        recorder.clear()
        recorder.add(SourceDiagnosticEntry(
            context: "单元测试",
            stage: "DNS探测",
            host: "lf3-shortplay-tos.snssdk.com",
            status: 0,
            elapsedMs: 25,
            category: .dnsError,
            errorDetail: "DNS 解析失败 (-1003)",
            suggestion: "检查网络 DNS 配置"
        ))
        recorder.add(SourceDiagnosticEntry(
            context: "单元测试",
            stage: "JS语法检查",
            status: 0,
            elapsedMs: 12,
            category: .jsError,
            errorDetail: "JS 执行报错: SyntaxError",
            suggestion: "更新 Spider 脚本"
        ))

        recorder.add(SourceDiagnosticEntry(
            context: "单元测试",
            stage: "搜索",
            host: "reading.snssdk.com",
            url: "https://reading.snssdk.com/reading/bookapi/search/tab/v?query=test&tab_type=29",
            method: "GET",
            logId: "20261026210000010000000000000000",
            status: 200,
            businessCode: "",
            errorCode: "SEARCH_REJECTED",
            elapsedMs: 85,
            category: .businessRejected,
            errorDetail: "官方搜索未返回剧集分类",
            suggestion: "当前游客凭据可能已过期，系统已自动重置会话。",
            responseSnippet: "{\"code\":0,\"search_tabs\":[{\"tab_type\":11,\"title\":\"综合\"}]}",
            searchTabsSummary: "分类列表[1]: [11:综合(10条)] (缺少 29:剧集 分类)"
        ))

        let report = recorder.report
        XCTAssertTrue(report.contains("糖葫芦Haw (THLRedLook) 核心技术诊断报告"))
        XCTAssertTrue(report.contains("应用版本:"))
        XCTAssertTrue(report.contains("数据源名称: hongguo"))
        XCTAssertTrue(report.contains("【DNS解析错误】"))
        XCTAssertTrue(report.contains("【JS报错】"))
        XCTAssertTrue(report.contains("排查建议: 检查网络 DNS 配置"))
        XCTAssertTrue(report.contains("排查建议: 更新 Spider 脚本"))
        XCTAssertTrue(report.contains("请求接口: https://reading.snssdk.com/reading/bookapi/search/tab/v"))
        XCTAssertTrue(report.contains("字节 LogID: 20261026210000010000000000000000"))
        XCTAssertTrue(report.contains("搜索分类详情: 分类列表[1]: [11:综合(10条)] (缺少 29:剧集 分类)"))
        XCTAssertTrue(report.contains("响应结构摘要:"))

        // 验证沙盒日志文件自动写入
        if let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
            let logFile = cacheDir.appendingPathComponent("diagnostics_latest.log")
            for _ in 0..<100 where !FileManager.default.fileExists(atPath: logFile.path) {
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            XCTAssertTrue(FileManager.default.fileExists(atPath: logFile.path), "诊断报告应自动写入沙盒文件")
        }

        let qr = recorder.qrText
        XCTAssertTrue(qr.contains("DNS解析错误"))
        XCTAssertTrue(qr.contains("JS报错"))
        print("THL_TV_DIAGNOSTICS_CLASSIFICATION_AND_REPORT dns=true offline=true timeout=true tls=true js=true http403=true http429=true report=true qr=true logTrace=true")
    }

    func testHongguoStripVipBadges() throws {
        // 1. 直接构造红果短剧
        let drama = Drama(
            id: "hongguo:789012",
            source: "hongguo",
            title: "全免费短剧测试",
            vip: true,
            tags: ["VIP", "逆袭", "付费短剧", "超前VIP", "都市", "付费"]
        )
        XCTAssertFalse(drama.isVIP, "红果短剧 isVIP 必须始终为 false")
        XCTAssertEqual(drama.vip, false, "红果短剧 vip 必须自动置为 false")
        XCTAssertEqual(drama.tags, ["逆袭", "都市"], "红果短剧 tags 必须过滤掉所有包含 vip 或 付费 的标签")

        // 2. JSON 解码红果短剧
        let jsonStr = """
        {
            "id": "hongguo:123456",
            "source": "hongguo",
            "title": "测试短剧",
            "vip": true,
            "tags": ["VIP专享", "甜宠", "付费短剧", "高甜", "超前付费"]
        }
        """
        let data = jsonStr.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(Drama.self, from: data)
        XCTAssertFalse(decoded.isVIP)
        XCTAssertEqual(decoded.vip, false)
        XCTAssertEqual(decoded.tags, ["甜宠", "高甜"])

        // 3. merge 保持清洗
        let merged = drama.merge(with: decoded)
        XCTAssertFalse(merged.isVIP)
        XCTAssertEqual(merged.vip, false)
        XCTAssertFalse(merged.tags.contains(where: { $0.lowercased().contains("vip") || $0.contains("付费") }))

        // 4. Episode 红果源分集校验
        let ep = Episode(id: "hongguo:123456_1", title: "第 1 集", number: 1, vip: false)
        XCTAssertFalse(ep.vip)
        print("THL_TV_HONGGUO_NO_VIP_VERIFIED drama.isVIP=false tags_cleaned=true episodes.vip=false")
    }

}

@MainActor
private final class DiscoveryProvider: DramaSourceProviderProtocol {
    typealias Page = (items: [Drama], hasMore: Bool, page: Int)
    var blocked: String?
    var pending: CheckedContinuation<Page, Error>?
    var failNext = false
    var requests: [String] = []
    let categories = ["all", "playlet", "motion_comic", "ai_playlet"].map { CatalogCategory(id: "app:discover:" + $0, name: $0) }

    func loadCategories(source: String) async throws -> [CatalogCategory] { categories }
    func loadCatalog(source: String, category: String, page: Int, query: String, force: Bool) async throws -> Page {
        let key = "\(category)/\(page)"
        requests.append(key)
        if blocked == key {
            return try await withCheckedThrowingContinuation { pending = $0 }
        }
        if failNext {
            failNext = false
            throw SourceAPIError.sourceUnavailable("合成分页失败")
        }
        return response(category, page)
    }
    func response(_ category: String, _ page: Int) -> Page {
        ([Drama(id: "\(category)/\(page)", title: category, category: category)], true, page)
    }
    func loadSuggestions(query: String) async throws -> [String] { [] }
    func loadDetail(drama: Drama) async throws -> DramaDetail { throw SourceAPIError.coreUninitialized }
    func loadRankingBoards() async throws -> [RankingBoard] { [] }
    func loadRankings(board: String, page: Int) async throws -> [Drama] { [] }
    func loadRecommendations(category: String) async throws -> [Drama] { [] }
}

extension LocalLibraryTests {
    private func eventually(_ condition: () -> Bool) async {
        for _ in 0..<200 {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertTrue(condition())
    }

    func testDiscoveryInitialGenreLoadsOnlyRequestedCategory() async throws {
        let (defaults, name) = try storage()
        defer { defaults.removePersistentDomain(forName: name) }
        let provider = DiscoveryProvider()
        let store = LocalStore(defaults: defaults)
        store.currentSourceId = "hongguo"
        let model = HomeViewModel(repository: provider, store: store)
        await model.reloadAll(initialCategory: "app:discover:motion_comic")
        XCTAssertEqual(model.selectedCategory.id, "app:discover:motion_comic")
        XCTAssertEqual(provider.requests, ["app:discover:motion_comic/1"])
        XCTAssertEqual(model.items.map(\.id), ["app:discover:motion_comic/1"])
        print("THL_DISCOVERY_MODEL initialCategory=true requestedGenreOnly=true")
    }

    func testDiscoverySwitchRejectsLatePaginationAndRestartsCursor() async throws {
        let (defaults, name) = try storage()
        defer { defaults.removePersistentDomain(forName: name) }
        let provider = DiscoveryProvider()
        let store = LocalStore(defaults: defaults)
        store.currentSourceId = "hongguo"
        let model = HomeViewModel(repository: provider, store: store)
        await model.reloadAll()
        XCTAssertEqual(model.categories.count, 4)
        XCTAssertEqual(model.selectedCategory.id, "app:discover:all")
        provider.blocked = "app:discover:all/2"
        let more = Task { await model.loadNextPage() }
        await eventually { provider.pending != nil }
        model.selectCategory(provider.categories[1], immediate: true)
        await eventually { model.items.first?.id == "app:discover:playlet/1" }
        provider.pending?.resume(returning: provider.response("app:discover:all", 2))
        provider.pending = nil
        await more.value
        XCTAssertEqual(model.items.map(\.id), ["app:discover:playlet/1"])
        XCTAssertFalse(model.isLoadingMore)
        provider.blocked = nil
        model.selectCategory(provider.categories[0], immediate: true)
        await eventually { model.items.first?.id == "app:discover:all/1" }
        await model.loadNextPage()
        XCTAssertEqual(model.items.map(\.id), ["app:discover:all/1", "app:discover:all/2"])
        print("THL_DISCOVERY_MODEL stalePaginationIgnored=true cursorRestarted=true")
    }

    func testDiscoveryRapidSwitchAndFailedPageRetry() async throws {
        let (defaults, name) = try storage()
        defer { defaults.removePersistentDomain(forName: name) }
        let provider = DiscoveryProvider()
        let store = LocalStore(defaults: defaults)
        store.currentSourceId = "hongguo"
        let model = HomeViewModel(repository: provider, store: store)
        await model.reloadAll()
        provider.blocked = "app:discover:playlet/1"
        model.selectCategory(provider.categories[1], immediate: true)
        await eventually { provider.pending != nil }
        model.selectCategory(provider.categories[2], immediate: true)
        await eventually { model.items.first?.id == "app:discover:motion_comic/1" }
        provider.pending?.resume(returning: provider.response("app:discover:playlet", 1))
        provider.pending = nil
        await Task.yield()
        XCTAssertEqual(model.items.map(\.id), ["app:discover:motion_comic/1"])
        XCTAssertFalse(model.isLoading)
        provider.failNext = true
        await model.loadNextPage()
        XCTAssertNotNil(model.errorMessage)
        XCTAssertEqual(model.items.count, 1)
        let count = provider.requests.count
        await model.loadNextPage()
        XCTAssertEqual(provider.requests.count, count)
        await model.retry()
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(model.items.map(\.id), ["app:discover:motion_comic/1", "app:discover:motion_comic/2"])
        XCTAssertEqual(provider.requests.suffix(2), ["app:discover:motion_comic/2", "app:discover:motion_comic/2"])
        print("THL_DISCOVERY_MODEL rapidSwitch=true staleFirstPageIgnored=true failedPageRetry=true")
    }
}

@MainActor
final class VideoFeedTests: XCTestCase {
    private func item(_ id: String) -> VideoFeedItem {
        VideoFeedItem(drama: Drama(id: id, title: id), episode: 1, position: 0)
    }

    func testFeedRetainsServerOrderDeduplicatesAndLoadsNext() async {
        var requested: [Int] = []
        let model = VideoFeedViewModel(preloadEnabled: false) { page, _ in
            requested.append(page)
            return VideoFeedPage(items: page == 1 ? [self.item("a"), self.item("b"), self.item("c"), self.item("d")] : [self.item("d"), self.item("e")], page: page, hasMore: page == 1)
        }
        await model.start()
        XCTAssertEqual(model.current?.id, "a")
        await model.next()
        await model.loadMore()
        XCTAssertEqual(model.items.map(\.id), ["a", "b", "c", "d", "e"])
        XCTAssertEqual(requested, [1, 2])
        for _ in 0..<6 { await model.next() }
        XCTAssertEqual(model.current?.id, "e")
        XCTAssertFalse(model.canGoNext)
        model.previous()
        XCTAssertEqual(model.current?.id, "d")
    }

    func testRetryReusesFailedPageAndRefreshChangesScope() async {
        var scopes: [String] = []
        var fail = true
        let model = VideoFeedViewModel(preloadEnabled: false) { page, session in
            scopes.append(session)
            if fail { throw NSError(domain: "fixture", code: 1) }
            return VideoFeedPage(items: [self.item("exact:7688558312157088793")], page: page, hasMore: false)
        }
        await model.start()
        XCTAssertNotNil(model.errorMessage)
        fail = false
        await model.retry()
        XCTAssertEqual(model.page, 1)
        XCTAssertEqual(model.current?.id, "exact:7688558312157088793")
        XCTAssertEqual(scopes[0], scopes[1])
        await model.refresh()
        XCTAssertNotEqual(scopes[1], scopes[2])
    }

    func testCursorExpiryRequiresFreshSessionAndRejectsLateResponse() async {
        var fail = true
        let model = VideoFeedViewModel(preloadEnabled: false) { page, _ in
            if fail { throw NSError(domain: "fixture", code: 1, userInfo: ["sourceErrorCode": "CURSOR_EXPIRED"]) }
            return VideoFeedPage(items: [self.item("fresh")], page: page, hasMore: false)
        }
        await model.start()
        XCTAssertTrue(model.needsRefresh)
        fail = false
        await model.retry()
        XCTAssertFalse(model.needsRefresh)
        XCTAssertEqual(model.current?.id, "fresh")
        var attempt = 0
        let racing = VideoFeedViewModel(preloadEnabled: false) { page, _ in
            attempt += 1
            let captured = attempt
            if captured == 1 { try? await Task.sleep(nanoseconds: 150_000_000) }
            return VideoFeedPage(items: [self.item(captured == 1 ? "stale" : "new")], page: page, hasMore: false)
        }
        let old = Task { await racing.start() }
        try? await Task.sleep(nanoseconds: 10_000_000)
        await racing.refresh()
        await old.value
        XCTAssertEqual(racing.items.map(\.id), ["new"])
    }
    func testFailedPaginationKeepsCurrentAndCanAdvanceAfterRetry() async {
        var pageTwoAttempts = 0
        let model = VideoFeedViewModel(preloadEnabled: false) { page, _ in
            if page == 1 { return VideoFeedPage(items: [self.item("a"), self.item("b"), self.item("c"), self.item("d")], page: 1, hasMore: true) }
            pageTwoAttempts += 1
            if pageTwoAttempts == 1 { throw NSError(domain: "network-fixture", code: -1001) }
            return VideoFeedPage(items: [self.item("e")], page: page, hasMore: false)
        }
        await model.start()
        await model.loadMore()
        XCTAssertEqual(model.current?.id, "a")
        XCTAssertNotNil(model.errorMessage)
        for _ in 0..<4 { await model.next() }
        XCTAssertEqual(model.current?.id, "e")
        XCTAssertEqual(pageTwoAttempts, 2)
    }

    func testEmptyPagesHaveBoundedRetryAndConcurrentNextDoesNotSkip() async {
        var requests = 0
        let empty = VideoFeedViewModel(preloadEnabled: false) { page, _ in
            requests += 1
            return VideoFeedPage(items: [], page: page, hasMore: true)
        }
        await empty.start()
        XCTAssertEqual(requests, 3)
        XCTAssertNotNil(empty.errorMessage)
        let model = VideoFeedViewModel(preloadEnabled: false) { page, _ in
            if page == 1 { return VideoFeedPage(items: [self.item("a")], page: 1, hasMore: true) }
            try? await Task.sleep(nanoseconds: 100_000_000)
            return VideoFeedPage(items: [self.item("b"), self.item("c")], page: page, hasMore: false)
        }
        await model.start()
        async let first: Void = model.next()
        async let second: Void = model.next()
        _ = await (first, second)
        XCTAssertEqual(model.current?.id, "b")
    }

    func testReenteringFeedKeepsCurrentDramaAndSession() async {
        var requests = 0
        let model = VideoFeedViewModel(preloadEnabled: false) { page, _ in
            requests += 1
            return VideoFeedPage(items: (1...10).map { self.item("drama-\($0)") }, page: page, hasMore: false)
        }
        await model.start()
        await model.next()
        await model.next()
        XCTAssertEqual(model.current?.id, "drama-3")
        let ids = model.items.map(\.id)
        await model.start()
        XCTAssertEqual(model.current?.id, "drama-3")
        XCTAssertEqual(model.items.map(\.id), ids)
        XCTAssertEqual(requests, 1)
    }

    func testRankingsSelectBoardClearsItemsAndShowsLoadingBeforeReload() async {
        let viewModel = RankingsViewModel()
        let board1 = RankingBoard(id: "board_1", name: "热播榜", description: "热播短剧")
        let board2 = RankingBoard(id: "board_2", name: "好评榜", description: "好评短剧")
        viewModel.boards = [board1, board2]
        viewModel.selectedBoard = board1
        let drama1 = Drama(id: "drama_1", title: "测试短剧1")
        viewModel.items = [drama1]
        viewModel.ranks = [drama1.id: 1]
        viewModel.hasMore = true

        viewModel.selectBoard(board2)
        XCTAssertEqual(viewModel.selectedBoard?.id, "board_2")
        XCTAssertTrue(viewModel.items.isEmpty)
        XCTAssertTrue(viewModel.ranks.isEmpty)
        XCTAssertFalse(viewModel.hasMore)
        XCTAssertTrue(viewModel.isLoading)
    }

}

private final class MemoryPlaybackProfile: @unchecked Sendable {
    private let lock = NSLock()
    private var profile: HongguoApkProfile?
    private var version: UInt64 = 0
    private var reads = 0
    private var pendingError: HongguoProfileStorageError?

    var revision: UInt64 { lock.withLock { version } }
    var readCount: Int { lock.withLock { reads } }
    func load() throws -> HongguoApkProfile? {
        try lock.withLock {
            reads += 1
            if let error = pendingError { pendingError = nil; throw error }
            return profile
        }
    }
    func failNextLoad(with error: HongguoProfileStorageError) { lock.withLock { pendingError = error } }
    func replace(with value: HongguoApkProfile?) { lock.withLock { profile = value; version &+= 1 } }
}

private final class LocalProfileDetailProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var requests = 0
    private static var unexpected = 0
    private static var versions: [UInt32] = []
    static var requestCount: Int { lock.withLock { requests } }
    static var unexpectedCount: Int { lock.withLock { unexpected } }
    static var signatureVersions: [UInt32] { lock.withLock { versions } }
    static func reset() { lock.withLock { requests = 0; unexpected = 0; versions = [] } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let normalizedPath = request.url?.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let isBatchDetail = normalizedPath == "novel/player/multi_video_detail/v1"
        let isSingleDetail = normalizedPath == "novel/player/video_detail/v1"
        guard (isBatchDetail || isSingleDetail),
              URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "device_id" })?.value == "7345678901234567100",
              let signature = request.value(forHTTPHeaderField: "x-medusa"), let data = Data(base64Encoded: signature), data.count >= 4,
              let time = UInt32(request.value(forHTTPHeaderField: "x-khronos") ?? "") else {
            Self.lock.withLock { Self.unexpected += 1 }
            client?.urlProtocol(self, didFailWithError: URLError(.cancelled))
            return
        }
        let version = data.prefix(4).enumerated().reduce(UInt32(0), { $0 | UInt32($1.element) << (8 * $1.offset) }) ^ time
        Self.lock.withLock { Self.requests += 1; Self.versions.append(version) }
        let singleEntry = #"{"video_data":{"series_title":"合成剧集","episode_cnt":1,"video_list":[{"vid":"7345678901234568000"}]}}"#
        let bodyText = isBatchDetail
            ? #"{"code":0,"data":{"7345678901234567000":"# + singleEntry + #","7345678901234567001":"# + singleEntry + #"}}"#
            : #"{"code":0,"data":"# + singleEntry + #"}"#
        let body = Data(bodyText.utf8)
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json; charset=utf-8"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@MainActor
final class SourceAliasAndSigningTests: XCTestCase {
    func testResolveSourceAliasTrimsWhitespaceAndIgnoresCase() {
        let original = THLRedLookSDK.configuration
        defer { THLRedLookSDK.configure(original) }

        THLRedLookSDK.configure(
            THLRedLookConfiguration(
                sourceAliases: ["alias1": "https://example.invalid/random-path.js"]
            )
        )

        XCTAssertEqual(THLRedLookSDK.resolveSourceAlias("alias1"), "https://example.invalid/random-path.js")
        XCTAssertEqual(THLRedLookSDK.resolveSourceAlias("  ALIAS1  "), "https://example.invalid/random-path.js")
        XCTAssertNil(THLRedLookSDK.resolveSourceAlias("unknown"))
        XCTAssertNil(THLRedLookSDK.resolveSourceAlias("   "))
    }

    func testSaveAndLoadCanonicalizesFileNameFromMetaId() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let sourcesDir = root.appendingPathComponent("sources")
        let registry = JSSourceRegistry(sourcesDirURL: sourcesDir)

        let script = """
        const meta = { id: "hongguo", name: "官方免费短剧", version: "1.0.0" };
        var spider = { meta: meta, init: function() {}, play: function() {} };
        """
        let active = try registry.saveAndLoad(script: script, fileName: "random_9f8e7d6c.js", autoSelect: true)
        XCTAssertEqual(active, "hongguo")
        XCTAssertNotNil(registry.installedSources["hongguo"])
        XCTAssertNotNil(registry.getScript(sourceId: "hongguo"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: sourcesDir.appendingPathComponent("random_9f8e7d6c.js").path))
    }

    func testTrustedHongguoSourceRequiresMatchingFingerprintAndInjectsSigningConfig() throws {
        let original = THLRedLookSDK.configuration
        defer { THLRedLookSDK.configure(original) }

        let templateScript = """
        const meta = { id: "hongguo", name: "官方免费短剧", version: "1.0.0" };
        var spider = {
            meta: meta,
            readSigningConfig: function() {
                return typeof __native_hongguo_signing_config === "function" ? __native_hongguo_signing_config() : null;
            }
        };
        """
        let validHash = SourceDiagnostics.fingerprint(templateScript)
        let polyfill = JSPolyfillService(httpSession: .shared, persistentDeviceSession: false)

        THLRedLookSDK.configure(
            THLRedLookConfiguration(
                trustedHongguoScriptSHA256s: ["0000000000000000000000000000000000000000000000000000000000000000"],
                signingConfigProvider: { (id: "synthetic-id", material: "synthetic-material") }
            )
        )
        XCTAssertFalse(JSPolyfillService.isTrustedHongguoSource(sourceId: "hongguo", script: templateScript))

        THLRedLookSDK.configure(
            THLRedLookConfiguration(
                trustedHongguoScriptSHA256s: [validHash]
            )
        )
        XCTAssertTrue(JSPolyfillService.isTrustedHongguoSource(sourceId: "hongguo", script: templateScript))
        XCTAssertTrue(JSPolyfillService.isTrustedHongguoSource(sourceId: "__official_account", script: templateScript))
        XCTAssertFalse(JSPolyfillService.isTrustedHongguoSource(sourceId: "thirdparty", script: templateScript))

        THLRedLookSDK.configure(
            THLRedLookConfiguration(
                trustedHongguoScriptSHA256s: [validHash],
                signingConfigProvider: { (id: "synthetic-id", material: "synthetic-material") }
            )
        )
        XCTAssertTrue(JSPolyfillService.isTrustedHongguoSource(sourceId: "hongguo", script: templateScript))
        XCTAssertTrue(JSPolyfillService.isTrustedHongguoSource(sourceId: "__official_account", script: templateScript))
        XCTAssertFalse(JSPolyfillService.isTrustedHongguoSource(sourceId: "thirdparty", script: templateScript))

        let ctx = try XCTUnwrap(JSContext())
        polyfill.setupContext(context: ctx, sourceId: "hongguo", script: templateScript, httpTrace: HttpTraceHolder())
        ctx.evaluateScript(templateScript)
        let cfg = ctx.evaluateScript("spider.readSigningConfig()")?.toDictionary() as? [String: String]
        XCTAssertEqual(cfg?["id"], "synthetic-id")
        XCTAssertEqual(cfg?["material"], "synthetic-material")
    }

    func testRealHongguoTemplateResolvesInjectedSigningConfigurationAndFailsWhenMissing() throws {
        let original = THLRedLookSDK.configuration
        defer { THLRedLookSDK.configure(original) }

        var probeDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        var templateURL: URL?
        for _ in 0..<8 {
            let candidate = probeDir.appendingPathComponent("assets/sources/hongguo.js")
            if FileManager.default.fileExists(atPath: candidate.path) {
                templateURL = candidate
                break
            }
            probeDir.deleteLastPathComponent()
        }
        let resolvedURL = try XCTUnwrap(templateURL, "无法定位 assets/sources/hongguo.js 模板文件")
        let templateScript = try String(contentsOf: resolvedURL, encoding: .utf8)
        XCTAssertTrue(templateScript.contains("__THL_HONGGUO_SIGNING_ID_BASE64__"))

        let polyfill = JSPolyfillService(httpSession: .shared, persistentDeviceSession: false)

        THLRedLookSDK.configure(THLRedLookConfiguration())
        let missingCtx = try XCTUnwrap(JSContext())
        polyfill.setupContext(context: missingCtx, sourceId: "hongguo", script: templateScript, httpTrace: HttpTraceHolder())
        missingCtx.evaluateScript(templateScript)
        XCTAssertNil(missingCtx.exception)
        let missingCode = missingCtx.evaluateScript("""
        (function() {
            try {
                globalThis.__hongguoLocalSign("https://example.invalid/test?a=1", null, 1700000000, {});
                return "";
            } catch (e) {
                return (e && e.code) ? String(e.code) : "UNKNOWN";
            }
        })()
        """)?.toString()
        XCTAssertEqual(missingCode, "SOURCE_CONFIGURATION_MISSING")

        let syntheticId = Data(repeating: 0x11, count: 9).base64EncodedString()
        let syntheticMaterial = Data(repeating: 0x22, count: 32).base64EncodedString()
        let templateHash = SourceDiagnostics.fingerprint(templateScript)

        THLRedLookSDK.configure(
            THLRedLookConfiguration(
                trustedHongguoScriptSHA256s: [templateHash],
                signingConfigProvider: { (id: syntheticId, material: syntheticMaterial) }
            )
        )
        let readyCtx = try XCTUnwrap(JSContext())
        polyfill.setupContext(context: readyCtx, sourceId: "hongguo", script: templateScript, httpTrace: HttpTraceHolder())
        readyCtx.evaluateScript(templateScript)
        XCTAssertNil(readyCtx.exception)
        let signed = readyCtx.evaluateScript("""
        globalThis.__hongguoLocalSign("https://example.invalid/test?a=1", null, 1700000000, { iid: "7345678901234567200", device_id: "7345678901234567100" })
        """)?.toDictionary() as? [String: Any]
        XCTAssertFalse((signed?["x-medusa"] as? String ?? "").isEmpty)
        XCTAssertFalse((signed?["x-gorgon"] as? String ?? "").isEmpty)
        XCTAssertEqual(signed?["x-khronos"] as? String, "1700000000")
    }

    private func isolatedStorage() throws -> (UserDefaults, String) {
        let name = "THLRedLook.QA.SourceAlias." + UUID().uuidString
        return (try XCTUnwrap(UserDefaults(suiteName: name)), name)
    }

    func testGuestDeviceSaveAndSyncGuardAccountAndUntrustedSources() async throws {
        let originalConfig = THLRedLookSDK.configuration
        defer { THLRedLookSDK.configure(originalConfig) }

        let trustedScript = "const meta = { id: 'hongguo', name: '官方测试', version: '999.0.0' }; var spider = { play: function() { return {}; } };"
        THLRedLookSDK.configure(THLRedLookConfiguration(trustedHongguoScriptSHA256s: [SourceDiagnostics.fingerprint(trustedScript)]))

        let (defaults, name) = try isolatedStorage()
        defer { defaults.removePersistentDomain(forName: name) }
        let existingGuest = #"{"device_id":"7345678901234567100","iid":"7345678901234567200"}"#
        defaults.set(existingGuest, forKey: "thl_tv_hongguo_device_session")
        defaults.set(2000.0, forKey: "thl_tv_hongguo_guest_created_at")

        let polyfill = JSPolyfillService(
            httpSession: .shared,
            persistentDeviceSession: true,
            deviceDefaults: defaults,
            timeProvider: { 3000.0 },
            accountSnapshot: {
                (HongguoAccountRecord(id: "u1", nickname: "账号", cookies: [HongguoCookie(name: "sessionid", value: "abc", domain: "reading.snssdk.com", path: "/", expires: nil)]), 5)
            }
        )

        let traceLoggedIn = HttpTraceHolder()
        let loggedInCtx = try XCTUnwrap(JSContext())
        polyfill.setupContext(context: loggedInCtx, sourceId: "hongguo", script: trustedScript, httpTrace: traceLoggedIn)
        XCTAssertTrue(traceLoggedIn.guestSnapshot.json.isEmpty)
        loggedInCtx.evaluateScript(#"__native_save_device('{"device_id":"7345678901234567888","iid":"7345678901234567999"}');"#)
        XCTAssertEqual(defaults.string(forKey: "thl_tv_hongguo_device_session"), existingGuest)
        XCTAssertFalse(polyfill.synchronizeGuestSession(loggedInCtx, sourceId: "hongguo", httpTrace: traceLoggedIn))

        let polyfillCustom = JSPolyfillService(
            httpSession: .shared,
            persistentDeviceSession: true,
            deviceDefaults: defaults,
            timeProvider: { 3000.0 },
            accountSnapshot: { (nil, 0) }
        )
        let customCtx = try XCTUnwrap(JSContext())
        let customScript = "const meta={id:'custom',name:'Custom',version:'1.0.0'};"
        polyfillCustom.setupContext(context: customCtx, sourceId: "custom", script: customScript, httpTrace: HttpTraceHolder())
        customCtx.evaluateScript(#"__native_save_device('{"device_id":"7345678901234567777","iid":"7345678901234567666"}');"#)
        XCTAssertEqual(defaults.string(forKey: "thl_tv_hongguo_device_session"), existingGuest)

        let guestCtx = try XCTUnwrap(JSContext())
        let traceGuest = HttpTraceHolder()
        polyfillCustom.setupContext(context: guestCtx, sourceId: "hongguo", script: trustedScript, httpTrace: traceGuest)
        guestCtx.evaluateScript(#"__native_save_device('invalid-json');"#)
        XCTAssertEqual(defaults.string(forKey: "thl_tv_hongguo_device_session"), existingGuest)
        XCTAssertEqual(defaults.double(forKey: "thl_tv_hongguo_guest_created_at"), 2000.0)

        defaults.set(#"{"device_id":"7345678901234567555","iid":"7345678901234567444"}"#, forKey: "thl_tv_hongguo_device_session")
        defaults.set(0.0, forKey: "thl_tv_hongguo_guest_created_at")
        XCTAssertFalse(polyfillCustom.synchronizeGuestSession(guestCtx, sourceId: "hongguo", httpTrace: traceGuest))
    }

    func testGuestSyncRetryTriggersOnNonFourEmptyResponsesAndManualRedirect() async throws {
        final class RedirectAndEmptyProtocol: URLProtocol {
            static let lock = NSLock()
            nonisolated(unsafe) static var attempts = 0
            nonisolated(unsafe) static var onAttempt2: (() -> Void)?
            override class func canInit(with request: URLRequest) -> Bool { true }
            override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
            override func stopLoading() {}
            override func startLoading() {
                if request.url?.path == "/redirect-test" {
                    let resp = HTTPURLResponse(url: request.url!, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: ["Location": "https://other.invalid/next"])!
                    client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
                    client?.urlProtocolDidFinishLoading(self)
                    return
                }
                let call = Self.lock.withLock { Self.attempts += 1; return Self.attempts }
                if call <= 2 {
                    if call == 2 {
                        Self.lock.withLock { Self.onAttempt2 }?()
                    }
                    let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json", "Content-Length": "0"])!
                    client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
                    client?.urlProtocolDidFinishLoading(self)
                    return
                }
                let data = Data(#"{"url":"https://cdn.test-media.invalid/recovered.mp4","quality":1080}"#.utf8)
                let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
                client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
            }
        }

        RedirectAndEmptyProtocol.lock.withLock {
            RedirectAndEmptyProtocol.attempts = 0
            RedirectAndEmptyProtocol.onAttempt2 = nil
        }
        defer { RedirectAndEmptyProtocol.lock.withLock { RedirectAndEmptyProtocol.onAttempt2 = nil } }
        let (defaults, name) = try isolatedStorage()
        defer { defaults.removePersistentDomain(forName: name) }
        let oldGuest = #"{"device_id":"7345678901234567101","iid":"7345678901234567201"}"#
        let freshGuest = #"{"device_id":"7345678901234567102","iid":"7345678901234567202"}"#
        defaults.set(oldGuest, forKey: "thl_tv_hongguo_device_session")
        defaults.set(100.0, forKey: "thl_tv_hongguo_guest_created_at")

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RedirectAndEmptyProtocol.self]
        let session = URLSession(configuration: config, delegate: HongguoBusinessRedirectDelegate(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let recorder = SourceDiagnostics()
        let bridge = NativeBridge(baseDirectory: root, httpSession: session, diagnostics: recorder, diagnosticContext: "同步测试", persistentDeviceSession: true, deviceDefaults: defaults, accountSnapshot: { (nil, 0) })
        let script = """
        const meta = { id: 'hongguo', name: '官方测试', version: '999.0.0' };
        var HongguoApp = { resetGuestSession: function() {} };
        var spider = {
            play: async function(flag, id, flags) {
                var did = (globalThis.__hongguoCachedDevice && globalThis.__hongguoCachedDevice.device_id) || '';
                if (did === '7345678901234567101') {
                    await fetch('https://reading.snssdk.com/reading/bookapi/video_tab/multi_video_model/v?attempt=1');
                    await fetch('https://api5-normal-sinfonlineb.fqnovel.com/reading/bookapi/video_tab/multi_video_model/v?attempt=2');
                    return { parse: 0, url: '', error: 'EMPTY_RESPONSE' };
                }
                var redir = await fetch('https://reading.snssdk.com/redirect-test', { redirect: 'manual' });
                if (redir.status !== 302) throw new Error('Expected manual redirect 302');
                var r = await fetch('https://reading.snssdk.com/reading/bookapi/video_tab/multi_video_model/v?attempt=3');
                return await r.json();
            }
        };
        """
        _ = try await bridge.request(action: "jsSource.saveAndLoad", payload: ["fileName": "hongguo.js", "script": script, "autoSelect": true])
        _ = try await bridge.request(action: "jsSource.identity", payload: [:])

        RedirectAndEmptyProtocol.lock.withLock {
            RedirectAndEmptyProtocol.onAttempt2 = {
                defaults.set(freshGuest, forKey: "thl_tv_hongguo_device_session")
                defaults.set(200.0, forKey: "thl_tv_hongguo_guest_created_at")
            }
        }

        let result = try await bridge.request(action: "resolve", payload: [
            "source": "hongguo",
            "drama": ["id": "hongguo:7345678901234567000", "source": "hongguo", "sourceId": "hongguo_7345678901234567000"],
            "index": 1
        ])
        XCTAssertEqual(result["url"] as? String, "https://cdn.test-media.invalid/recovered.mp4")
        XCTAssertTrue(recorder.entries.contains { $0.stage == "游客会话同步" })
    }

    func testBrokenOfficialSourceReportsInitFailureAndSeriesIdNormalized() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let (defaults, name) = try isolatedStorage()
        defer { defaults.removePersistentDomain(forName: name) }

        let recorder = SourceDiagnostics()
        let bridge = NativeBridge(baseDirectory: root, diagnostics: recorder, diagnosticContext: "异常测试", persistentDeviceSession: false, deviceDefaults: defaults, accountSnapshot: { (nil, 0) })
        let broken = "const meta = { id: 'hongguo', name: 'Broken', version: '999.0.0' }; const spider = {};"
        _ = try await bridge.request(action: "jsSource.saveAndLoad", payload: ["fileName": "hongguo.js", "script": broken, "autoSelect": true])
        do {
            _ = try await bridge.request(action: "resolve", payload: ["source": "hongguo", "drama": ["id": "hongguo:12345"], "index": 1])
            XCTFail("Expected SOURCE_INIT_FAILED")
        } catch {
            XCTAssertEqual((error as NSError).userInfo["diagnosticCode"] as? String, "SOURCE_INIT_FAILED")
        }

        let valid = """
        const meta = { id: 'hongguo', name: 'Valid', version: '999.0.1' };
        var spider = {
            detail: async function(id) {
                return { list: [{ vod_id: id, vod_name: '标准化剧集', vod_play_url: '第1集$' + id + '_999999999999' }] };
            },
            play: async function(flag, url, flags) {
                var sid = (flags && flags[0] && flags[0].seriesId) || '';
                return { url: 'https://cdn.test-media.invalid/' + sid + '.mp4', quality: 1080 };
            }
        };
        """
        _ = try await bridge.request(action: "jsSource.saveAndLoad", payload: ["fileName": "hongguo.js", "script": valid, "autoSelect": true])
        let detail = try await bridge.request(action: "detail", payload: ["source": "hongguo", "drama": ["id": "hongguo:7345678901234567000", "sourceId": "hongguo_7345678901234567000"]])
        let chapters = try XCTUnwrap(detail["chapters"] as? [[String: Any]])
        XCTAssertEqual(chapters.first?["url"] as? String, "7345678901234567000_999999999999")
        let resolved = try await bridge.request(action: "resolve", payload: ["source": "hongguo", "drama": ["id": "hongguo:7345678901234567000", "sourceId": "hongguo:7345678901234567000"], "index": 1])
        XCTAssertEqual(resolved["url"] as? String, "https://cdn.test-media.invalid/7345678901234567000.mp4")
    }

    func testTaskCancellationAbortsPendingNetworkRequestPromptly() async throws {
        final class HangingProtocol: URLProtocol {
            static let lock = NSLock()
            nonisolated(unsafe) static var startedCount = 0
            nonisolated(unsafe) static var stoppedCount = 0
            override class func canInit(with request: URLRequest) -> Bool { true }
            override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
            override func startLoading() {
                Self.lock.withLock { Self.startedCount += 1 }
            }
            override func stopLoading() {
                Self.lock.withLock { Self.stoppedCount += 1 }
                client?.urlProtocol(self, didFailWithError: URLError(.cancelled))
            }
        }

        HangingProtocol.lock.withLock {
            HangingProtocol.startedCount = 0
            HangingProtocol.stoppedCount = 0
        }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [HangingProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let (defaults, name) = try isolatedStorage()
        defer { defaults.removePersistentDomain(forName: name) }

        let bridge = NativeBridge(baseDirectory: root, httpSession: session, persistentDeviceSession: false, deviceDefaults: defaults, accountSnapshot: { (nil, 0) })
        let script = """
        const meta = { id: 'hongguo', name: '挂起测试', version: '999.0.0' };
        var spider = {
            play: async function() {
                await fetch('https://reading.snssdk.com/slow', { timeoutMs: 25000 });
                return { url: 'https://cdn.example.com/never.mp4' };
            }
        };
        """
        _ = try await bridge.request(action: "jsSource.saveAndLoad", payload: ["fileName": "hongguo.js", "script": script, "autoSelect": true])

        let started = Date()
        let task = Task {
            try await bridge.request(action: "resolve", payload: ["source": "hongguo", "drama": ["id": "hongguo:123"], "index": 1])
        }
        let waitStart = Date()
        while HangingProtocol.lock.withLock({ HangingProtocol.startedCount }) == 0 && Date().timeIntervalSince(waitStart) < 5.0 {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertGreaterThanOrEqual(HangingProtocol.lock.withLock { HangingProtocol.startedCount }, 1)
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {
        }
        let elapsed = Date().timeIntervalSince(started)
        XCTAssertLessThan(elapsed, 3.0)
        let stopDeadline = Date().addingTimeInterval(1.0)
        while HangingProtocol.lock.withLock({ HangingProtocol.stoppedCount }) == 0 && Date() < stopDeadline {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertGreaterThanOrEqual(HangingProtocol.lock.withLock { HangingProtocol.stoppedCount }, 1)
    }

    @MainActor
    func testSearchViewModelRetainsResultsWhenActiveSourceUnchanged() async throws {
        final class SearchStubProtocol: URLProtocol {
            override class func canInit(with request: URLRequest) -> Bool { true }
            override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
            override func stopLoading() {}
            override func startLoading() {
                let url = request.url!
                let body: Data
                if url.path.contains("device_register") {
                    body = Data(#"{"device_id_str":"7345678901234567101","install_id_str":"7345678901234567201"}"#.utf8)
                } else if url.path.contains("search/tab/v") {
                    body = try! JSONSerialization.data(withJSONObject: ["code": 0, "search_tabs": [[
                        "tab_type": 29, "title": "剧集", "has_more": false, "next_offset": 0,
                        "data": [["video_data": [["series_id": "7345678901234567123", "title": "测试保留剧", "episode_cnt": 20]]]]
                    ]]])
                } else {
                    body = Data(#"{"code":0}"#.utf8)
                }
                client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: body)
                client?.urlProtocolDidFinishLoading(self)
            }
        }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SearchStubProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let (defaults, name) = try isolatedStorage()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(#"{"device_id":"7345678901234567101","iid":"7345678901234567201"}"#, forKey: "thl_tv_hongguo_device_session")
        defaults.set("hongguo", forKey: "zgj_tv_current_source")

        let bridge = NativeBridge(baseDirectory: root, httpSession: session, persistentDeviceSession: true, deviceDefaults: defaults, accountSnapshot: { (nil, 0) })
        let repo = NativeRepository(bridge: bridge, playbackBridge: bridge)
        let store = LocalStore(defaults: defaults)
        await JSSourceService.shared.initialize()

        let vm = SearchViewModel(repository: repo, store: store)
        await vm.executeSearch(keyword: "测试")
        XCTAssertTrue(vm.hasSearched)
        XCTAssertEqual(vm.searchResults.count, 1)

        store.applySyncedData(history: [], follows: [:], followedDramas: [], source: "other_device_only_source", danmaku: true)
        try await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertTrue(vm.hasSearched)
        XCTAssertEqual(vm.searchResults.count, 1)
    }

    @MainActor
    func testSearchViewModelLoadMoreRetainsEmptySourceItemsAndDeduplicates() async throws {
        final class PagedSearchStubProtocol: URLProtocol {
            override class func canInit(with request: URLRequest) -> Bool { true }
            override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
            override func stopLoading() {}
            override func startLoading() {
                let url = request.url!
                let body: Data
                if url.path.contains("device_register") {
                    body = Data(#"{"device_id_str":"7345678901234567102","install_id_str":"7345678901234567202"}"#.utf8)
                } else if url.path.contains("search/tab/v") {
                    let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
                    let offset = Int(queryItems?.first(where: { $0.name == "offset" || $0.name == "passback" })?.value ?? "0") ?? 0
                    if offset == 0 {
                        body = try! JSONSerialization.data(withJSONObject: ["code": 0, "search_tabs": [[
                            "tab_type": 29, "title": "剧集", "has_more": true, "next_offset": 10,
                            "data": [["video_data": [["series_id": "7345678901234567201", "title": "首页结果1", "episode_cnt": 10]]]]
                        ]]])
                    } else {
                        body = try! JSONSerialization.data(withJSONObject: ["code": 0, "search_tabs": [[
                            "tab_type": 29, "title": "剧集", "has_more": false, "next_offset": 20,
                            "data": [["video_data": [
                                ["series_id": "7345678901234567201", "title": "首页结果1", "episode_cnt": 10],
                                ["series_id": "7345678901234567202", "title": "翻页结果2", "episode_cnt": 20]
                            ]]]
                        ]]])
                    }
                } else {
                    body = Data(#"{"code":0}"#.utf8)
                }
                client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: body)
                client?.urlProtocolDidFinishLoading(self)
            }
        }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [PagedSearchStubProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let (defaults, name) = try isolatedStorage()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(#"{"device_id":"7345678901234567102","iid":"7345678901234567202"}"#, forKey: "thl_tv_hongguo_device_session")
        defaults.set("hongguo", forKey: "zgj_tv_current_source")

        let bridge = NativeBridge(baseDirectory: root, httpSession: session, persistentDeviceSession: true, deviceDefaults: defaults, accountSnapshot: { (nil, 0) })
        let repo = NativeRepository(bridge: bridge, playbackBridge: bridge)
        let store = LocalStore(defaults: defaults)
        await JSSourceService.shared.initialize()

        let vm = SearchViewModel(repository: repo, store: store)
        await vm.executeSearch(keyword: "分页")
        XCTAssertEqual(vm.searchResults.map(\.title), ["首页结果1"])
        XCTAssertTrue(vm.hasMore)

        await vm.loadMore()
        XCTAssertEqual(vm.searchResults.map(\.title), ["首页结果1", "翻页结果2"])
        XCTAssertFalse(vm.hasMore)
    }
}
