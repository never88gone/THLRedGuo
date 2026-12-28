import XCTest
import Foundation
import JavaScriptCore
@testable import THLRedLookFramework

private final class SearchFixtureProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var failedOnce = false
    private static var filtered = false
    private static var attempts = 0
    private static var registrations = 0

    static func configure(filtered: Bool) {
        lock.lock()
        self.filtered = filtered
        failedOnce = false
        attempts = 0
        registrations = 0
        lock.unlock()
    }

    static var counts: (Int, Int) {
        lock.lock()
        defer { lock.unlock() }
        return (attempts, registrations)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        Self.lock.lock()
        let isRegistration = url.path.contains("device_register")
        if isRegistration { Self.registrations += 1 } else { Self.attempts += 1 }
        let filtered = Self.filtered
        let fail = !isRegistration && !filtered && !Self.failedOnce
        if fail { Self.failedOnce = true }
        Self.lock.unlock()
        if fail {
            client?.urlProtocol(self, didFailWithError: NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotFindHost))
            return
        }
        let text: String
        if isRegistration {
            text = #"{"device_id_str":"7345678901234567100","install_id_str":"7345678901234567200"}"#
        } else if filtered {
            text = #"{"code":0,"search_tabs":[{"tab_type":11,"title":"综合","data":[]},{"tab_type":1,"title":"小说","data":[]},{"tab_type":2,"title":"听书","data":[]}]}"#
        } else {
            text = #"{"code":0,"search_tabs":[{"tab_type":29,"title":"剧集","has_more":false,"next_offset":0,"data":[{"video_data":[{"series_id":"7345678901234567000","title":"合成搜索剧","episode_cnt":30}]}]}]}"#
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json; charset=utf-8", "x-tt-logid": "synthetic-log-001"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(text.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor
final class OverseasSearchTests: XCTestCase {
    private func bridge(_ recorder: SourceDiagnostics) throws -> NativeBridge {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SearchFixtureProtocol.self]
        let session = URLSession(configuration: config)
        addTeardownBlock { session.invalidateAndCancel() }
        return NativeBridge(baseDirectory: directory, httpSession: session, diagnostics: recorder, diagnosticContext: "合成网络", persistentDeviceSession: false)
    }

    func testNativeDNSFailureRetriesOnceAndRetainsCause() async throws {
        SearchFixtureProtocol.configure(filtered: false)
        let recorder = SourceDiagnostics()
        let core = try bridge(recorder)
        let result = try await core.request(action: "catalog", payload: ["source": "hongguo", "query": "合成剧", "page": 1])
        XCTAssertEqual((result["items"] as? [Any])?.count, 1)
        XCTAssertEqual(SearchFixtureProtocol.counts.0, 3)
        XCTAssertEqual(SearchFixtureProtocol.counts.1, 1)
        XCTAssertTrue(recorder.entries.contains { $0.category == .dnsError && $0.errorCode.hasPrefix("DNS") })
    }

    func testTaiwanFilteredTabsNeverReportHealthyEmptySuccess() async throws {
        SearchFixtureProtocol.configure(filtered: true)
        let recorder = SourceDiagnostics()
        let core = try bridge(recorder)
        do {
            _ = try await core.request(action: "catalog", payload: ["source": "hongguo", "query": "合成剧", "page": 1])
            XCTFail("Filtered categories must be visible as a diagnostic failure")
        } catch {
            XCTAssertEqual((error as NSError).userInfo["diagnosticCode"] as? String, "SEARCH_TAB_MISSING")
            XCTAssertTrue(((error as NSError).userInfo["diagnosticAdvice"] as? String)?.contains("短剧分类") == true)
        }
        XCTAssertEqual(SearchFixtureProtocol.counts.0, 2)
        XCTAssertTrue(recorder.entries.contains { $0.failed && $0.errorCode == "SEARCH_TAB_MISSING" })
        XCTAssertTrue(recorder.report.contains("synthetic-log-001"))
        XCTAssertTrue(recorder.report.contains("11:综合"))
    }

    func testExportOnlyKeepsStructuralResponseAndSafeQueryFields() throws {
        let recorder = SourceDiagnostics()
        recorder.record(url: URL(string: "https://reading.snssdk.com/reading/bookapi/search/tab/v?tab_type=29&query=private-query&device_id=private-device&token=private-token")!, context: "合成诊断", elapsedMs: 10, status: 200,
                        body: #"{"code":0,"device_id":"private-device","cookie":"private-cookie","query":"private-query","search_tabs":[{"tab_type":11,"title":"综合","data":[]}]}"#,
                        headers: ["x-tt-logid": "synthetic-log-001"])
        let report = recorder.report
        XCTAssertFalse(report.contains("private-"))
        XCTAssertTrue(report.contains("tab_type=29"))
        XCTAssertTrue(report.contains("synthetic-log-001"))
        XCTAssertTrue(report.contains("SEARCH_TAB_MISSING"))
        XCTAssertFalse(SourceDiagnostics.redact("Cookie=private-cookie device_id=private-device").contains("private-"))
        XCTAssertFalse(SourceDiagnostics.redact("Authorization: Bearer private-token\nCookie: sid=private-session; extra=private-cookie").contains("private-"))
        XCTAssertFalse(SourceDiagnostics.redact(#"{"device_id_str":"private-device","query":"private-query"}"#).contains("private-"))
    }

    func testBusinessFailureExportsCodeWithoutRawMessageOrExpiryClaim() {
        let body = #"{"code":1001,"message":"private-message-secret"}"#
        let recorder = SourceDiagnostics()
        recorder.record(url: URL(string: "https://reading.snssdk.com/reading/bookapi/search/tab/v")!, context: "合成诊断", elapsedMs: 10, status: 200, body: body)
        XCTAssertEqual(recorder.entries.last?.businessCode, "1001")
        XCTAssertEqual(recorder.entries.last?.errorCode, "BUSINESS_REJECTED")
        XCTAssertTrue(recorder.report.contains("1001"))
        XCTAssertFalse(recorder.report.contains("private-message-secret"))
        XCTAssertFalse(recorder.report.contains("已自动重置"))
        XCTAssertTrue(recorder.qrText.hasPrefix("THL:FAIL"))
        XCTAssertFalse(recorder.qrText.contains("private-message-secret"))
        XCTAssertFalse(recorder.qrText.contains("已自动重置"))
        let classified = SourceDiagnostics.classify(error: nil, httpStatus: 200, body: body)
        XCTAssertFalse(classified.reason.contains("private-message-secret"))
        XCTAssertFalse(classified.suggestion.contains("已自动重置"))
    }

    func testPhoneDownloadsSanitizedReportAndClosingRevokesLink() async throws {
        let server = DiagnosticsShareServer()
        server.start(report: "合成诊断\nCookie=private-cookie\n<script>alert(1)</script>")
        defer { server.stop() }
        for _ in 0..<100 {
            if server.url != nil { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        let url = try XCTUnwrap(server.url)
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 2
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let (page, pageResponse) = try await session.data(from: url)
        XCTAssertEqual((pageResponse as? HTTPURLResponse)?.statusCode, 200)
        let html = String(decoding: page, as: UTF8.self)
        XCTAssertTrue(html.contains("复制报告"))
        XCTAssertTrue(html.contains("下载日志文件"))
        XCTAssertTrue(html.contains("&lt;script&gt;alert(1)&lt;/script&gt;"))
        XCTAssertFalse(html.contains("private-cookie"))
        let (text, response) = try await session.data(from: url.appendingPathComponent("report.txt"))
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertTrue(String(decoding: text, as: UTF8.self).contains("合成诊断"))
        XCTAssertFalse(String(decoding: text, as: UTF8.self).contains("private-cookie"))
        XCTAssertTrue((response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")?.contains("attachment") == true)
        var missing = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        missing.path = "/wrong-token"
        let (_, denied) = try await session.data(from: missing.url!)
        XCTAssertEqual((denied as? HTTPURLResponse)?.statusCode, 404)
        server.stop()
        XCTAssertNil(server.url)
        try await Task.sleep(nanoseconds: 100_000_000)
        do {
            _ = try await session.data(from: url)
            XCTFail("Closed report must not remain available")
        } catch {}
    }
}

private final class PlaybackResponseFixtureProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var nonUTF8 = false
    private static var savedGuestMode = ""
    private static var registeredGuestExpired = false
    private static var registrations = 0
    private static var modelTimes: [Date] = []
    private static var legacyModels = 0
    private static var modelRoutes: [String] = []
    private static var webRequests = 0
    private static var implicitCookieRequests = 0
    private static var searchOffsets: [String] = []
    private static var searchDeviceIds: [String] = []
    private static var failSearchWithRisk = false
    private static var onFourthModel: (() -> Void)?

    static func configure(nonUTF8: Bool = false, savedGuestMode: String = "") {
        lock.lock()
        defer { lock.unlock() }
        self.nonUTF8 = nonUTF8
        self.savedGuestMode = savedGuestMode
        registeredGuestExpired = false
        registrations = 0
        modelTimes = []
        legacyModels = 0
        modelRoutes = []
        webRequests = 0
        implicitCookieRequests = 0
        searchOffsets = []
        searchDeviceIds = []
        failSearchWithRisk = false
        onFourthModel = nil
    }

    static var observedSearchDeviceIds: [String] { lock.withLock { searchDeviceIds } }
    static func setFailSearchWithRisk(_ value: Bool) { lock.withLock { failSearchWithRisk = value } }

    static func expireRegisteredGuest() {
        lock.withLock { registeredGuestExpired = true }
    }

    static func acceptUpdatedGuest() {
        lock.withLock {
            savedGuestMode = "expiry"
            registeredGuestExpired = true
        }
    }

    static var observedSearchOffsets: [String] { lock.withLock { searchOffsets } }

    static func afterFourthModel(_ action: @escaping () -> Void) {
        lock.withLock { onFourthModel = action }
    }

    static func acceptSavedGuest() { lock.withLock { savedGuestMode = "restored" } }

    static func rejectAllModels() { lock.withLock { savedGuestMode = "empty" } }

    static var counts: (registrations: Int, modelTimes: [Date], legacyModels: Int, modelRoutes: [String], webRequests: Int, implicitCookieRequests: Int) {
        lock.lock()
        defer { lock.unlock() }
        return (registrations, modelTimes, legacyModels, modelRoutes, webRequests, implicitCookieRequests)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        let registration = url.path.contains("device_register")
        let multi = url.path.contains("multi_video_model")
        let legacy = !multi && url.path.contains("video_model")
        Self.lock.lock()
        let nonUTF8 = Self.nonUTF8
        let mode = Self.savedGuestMode
        if request.httpShouldHandleCookies || request.value(forHTTPHeaderField: "Cookie") != nil { Self.implicitCookieRequests += 1 }
        if registration { Self.registrations += 1 }
        let registrationCount = Self.registrations
        let registeredExpired = Self.registeredGuestExpired
        if multi && url.host == "api5-normal-sinfonlineb.fqnovel.com" { Self.modelTimes.append(Date()) }
        if legacy { Self.legacyModels += 1 }
        if multi || legacy { Self.modelRoutes.append((url.host ?? "") + url.path) }
        if url.host == "hongguoduanju.com" { Self.webRequests += 1 }
        let searchOffset = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "offset" }?.value ?? "0"
        let requestDeviceId = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "device_id" }?.value ?? ""
        if url.path.contains("search/tab/v") {
            Self.searchOffsets.append(searchOffset)
            Self.searchDeviceIds.append(requestDeviceId)
        }
        let failSearch = Self.failSearchWithRisk && url.path.contains("search/tab/v")
        let fourthAction = Self.modelRoutes.count == 4 && (multi || legacy) ? Self.onFourthModel : nil
        Self.lock.unlock()
        fourthAction?()
        let bytes: Data
        var headers = ["Content-Type": "application/json; charset=utf-8", "X-Tt-Logid": "synthetic-playback-log", "Set-Cookie": "private-cookie", "X-Untrusted": "private-header"]
        let status: Int
        if registration {
            status = 200
            let prefix = mode == "expiry" && registrationCount > 1 ? "735" : "734"
            bytes = Data(("{\"device_id_str\":\"" + prefix + "5678901234567100\",\"install_id_str\":\"" + prefix + "5678901234567200\"}").utf8)
        } else if request.httpMethod == "HEAD" {
            status = 200
            bytes = Data()
            headers["Content-Type"] = "video/mp4"
        } else if url.path.contains("search/tab/v") {
            status = 200
            if failSearch {
                bytes = try! JSONSerialization.data(withJSONObject: ["code": 1001, "message": "SEARCH_REJECTED"])
            } else {
                let id = searchOffset == "0" ? "7345678901234567123" : "7345678901234567124"
                bytes = try! JSONSerialization.data(withJSONObject: ["code": 0, "search_tabs": [[
                    "tab_type": 29, "title": "剧集", "has_more": searchOffset == "0", "next_offset": 6,
                    "passback": "sticky-cursor", "search_id": "synthetic-search",
                    "data": [["video_data": [["series_id": id, "title": "合成剧", "episode_cnt": 30]]]]
                ]]])
            }
        } else if multi || legacy {
            let old = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.contains { $0.name == "device_id" && $0.value == "7335678901234567100" } == true
            status = mode == "forbidden" ? 403 : 200
            let renewed = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.contains { $0.name == "device_id" && $0.value == "7355678901234567100" } == true
            if (mode == "restored" && old) || (mode == "recover" && !old) || (mode == "expiry" && !old && (!registeredExpired || renewed)) {
                let media = Data("https://fixture.qznovelvod.com/full.mp4".utf8).base64EncodedString()
                let entry: [String: Any] = ["video_model": ["video_list": ["main": ["codec_type": "h264", "vwidth": 1080, "vheight": 1920, "main_url": media]]]]
                if url.path.contains("video_tab/multi_video_model") {
                    bytes = try! JSONSerialization.data(withJSONObject: ["code": 0, "data": ["video_model_data": ["7345678901234568456": entry]]])
                } else if url.path.hasPrefix("/novel/player/video_model") {
                    bytes = try! JSONSerialization.data(withJSONObject: ["code": 0, "data": entry])
                } else {
                    bytes = try! JSONSerialization.data(withJSONObject: ["code": 0, "data": ["7345678901234568456": entry]])
                }
            } else { bytes = nonUTF8 ? Data([0xff, 0xfe, 0x80, 0x00]) : Data() }
            headers["Content-Type"] = nonUTF8 ? "application/x-protobuf" : "application/json"
            headers["Content-Encoding"] = "br"
            headers["Content-Length"] = String(bytes.count)
        } else {
            status = 404
            bytes = Data()
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: bytes)
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor
final class OverseasPlaybackTests: XCTestCase {
    func testModelDiagnosticsRecordOnlyHeaderPresence() throws {
        PlaybackResponseFixtureProtocol.configure()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [PlaybackResponseFixtureProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let recorder = SourceDiagnostics()
        let bridge = JSPolyfillService(httpSession: session, diagnostics: recorder, persistentDeviceSession: false,
                                       playbackProfileLoader: { nil }, accountSnapshot: { (nil, 0) })
        let context = try XCTUnwrap(JSContext())
        bridge.setupContext(context: context, sourceId: "custom", script: "", httpTrace: HttpTraceHolder())
        let url = "https://reading.snssdk.com/novel/player/video_model/v1/?token=private-query"
        let fetch = try XCTUnwrap(context.objectForKeyedSubscript("__native_fetch"))
        for fields in [["X-mEDusA": "private-header"], [:], ["x-medusa": " "]] {
            _ = fetch.call(withArguments: [url, ["headers": fields]])
        }
        XCTAssertEqual(recorder.entries.map(\.hasMedusa), [true, false, false])
        XCTAssertEqual(recorder.entries.map(\.bodyBytes), [0, 0, 0])
        XCTAssertEqual(recorder.entries.map(\.declaredBodyBytes), [0, 0, 0])
        XCTAssertTrue(recorder.entries.allSatisfy { $0.errorCode == "EMPTY_RESPONSE" && $0.businessCode.isEmpty })
        let target = try XCTUnwrap(URL(string: url))
        PlaybackResponseFixtureProtocol.configure(savedGuestMode: "recover")
        _ = fetch.call(withArguments: [url, ["headers": ["X-Medusa": "private-marker"]]])
        let success = try XCTUnwrap(recorder.entries.last)
        XCTAssertEqual(success.hasMedusa, true)
        XCTAssertEqual(success.businessCode, "0")
        XCTAssertGreaterThan(success.bodyBytes ?? 0, 0)
        XCTAssertFalse(success.failed)
        PlaybackResponseFixtureProtocol.configure(nonUTF8: true)
        _ = fetch.call(withArguments: [url, ["headers": [:]]])
        let undecodable = try XCTUnwrap(recorder.entries.last)
        XCTAssertEqual(undecodable.status, 200)
        XCTAssertEqual(undecodable.bodyBytes, 4)
        XCTAssertEqual(undecodable.declaredBodyBytes, 4)
        XCTAssertEqual(undecodable.errorCode, "RESPONSE_NOT_UTF8")
        XCTAssertTrue(undecodable.businessCode.isEmpty)
        recorder.record(url: target, context: "拒绝", elapsedMs: 2, status: 403,
                        body: #"{"status_code":104}"#, hasMedusa: false)
        XCTAssertEqual(recorder.entries.last?.businessCode, "104")
        XCTAssertTrue(recorder.entries.last?.failed == true)
        let body = #"{"BaseResp":{"StatusCode":101000},"message":"private-body"}"#
        recorder.record(url: target, context: "单集", elapsedMs: 1, status: 200, body: body,
                        headers: ["Content-Length": "21"], bodyBytes: body.utf8.count, hasMedusa: true)
        XCTAssertEqual(recorder.entries.last?.businessCode, "101000")
        XCTAssertEqual(recorder.entries.last?.declaredBodyBytes, 21)
        XCTAssertEqual(recorder.entries.last?.bodyBytes, body.utf8.count)
        recorder.record(url: target, context: "超时", elapsedMs: 1, status: 0, body: "",
                        bodyBytes: 0, hasMedusa: false, error: URLError(.timedOut))
        XCTAssertNil(recorder.entries.last?.bodyBytes)
        recorder.record(url: target, context: "中断", elapsedMs: 1, status: 200, body: "",
                        headers: ["Content-Length": "20"], bodyBytes: 3, hasMedusa: false,
                        error: URLError(.networkConnectionLost))
        XCTAssertEqual(recorder.entries.last?.bodyBytes, 3)
        XCTAssertEqual(recorder.entries.last?.declaredBodyBytes, 20)
        XCTAssertNotEqual(recorder.entries.last?.errorCode, "EMPTY_RESPONSE")
        let report = recorder.report
        for text in ["X-Medusa 携带：是", "X-Medusa 携带：否", "接收字节：未知", "业务码：101000", "业务码：未取得"] {
            XCTAssertTrue(report.contains(text))
        }
        XCTAssertFalse(report.contains("private-"))
        let qr = recorder.qrText
        XCTAssertFalse(qr.contains("private-"))
        XCTAssertTrue(qr.contains("X-Medusa 携带：是"))
        XCTAssertTrue(qr.contains("业务码：101000"))
        XCTAssertLessThanOrEqual(qr.utf8.count, 2300)
    }

    private let seriesId = "7345678901234567123"
    private let videoId = "7345678901234568456"

    private func bridge(_ recorder: SourceDiagnostics) throws -> NativeBridge {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [PlaybackResponseFixtureProtocol.self]
        let session = URLSession(configuration: config)
        addTeardownBlock { session.invalidateAndCancel() }
        return NativeBridge(baseDirectory: root, httpSession: session, diagnostics: recorder, diagnosticContext: "合成海外取流", persistentDeviceSession: false, accountSnapshot: { (nil, 0) })
    }

    private func model(_ core: NativeBridge) throws -> PlayerViewModel {
        let suite = "THLRedLook.OverseasPlayback." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let episode = Episode(id: videoId, title: "合成分集", number: 1, raw: try JSONSerialization.data(withJSONObject: ["url": "https://hongguoduanju.com/player/\(seriesId)/\(videoId)"]))
        let repository = NativeRepository(bridge: core, playbackBridge: core)
        let model = PlayerViewModel(drama: Drama(id: "hongguo:\(seriesId)", source: "hongguo", sourceId: seriesId, title: "合成海外取流"), allEpisodes: [episode], repository: repository, preloadingRepository: repository, store: LocalStore(defaults: defaults, cloudUpload: { _ in }))
        model.danmakuEnabled = false
        return model
    }

    private func failure(nonUTF8: Bool, code: String, bytes: Int) async throws {
        PlaybackResponseFixtureProtocol.configure(nonUTF8: nonUTF8)
        let recorder = SourceDiagnostics()
        let core = try bridge(recorder)
        do {
            _ = try await core.request(action: "resolve", payload: ["source": "hongguo", "drama": ["id": "hongguo:\(seriesId)"], "index": 184, "chapter": ["url": "https://hongguoduanju.com/player/\(seriesId)/\(videoId)"]])
            XCTFail("Expected unusable playback response")
        } catch {
            XCTAssertEqual((error as NSError).userInfo["diagnosticCode"] as? String, code)
        }
        let counts = PlaybackResponseFixtureProtocol.counts
        XCTAssertEqual(counts.registrations, nonUTF8 ? 1 : 2)
        XCTAssertEqual(counts.modelTimes.count, 2)
        XCTAssertEqual(counts.legacyModels, 1)
        XCTAssertEqual(counts.modelRoutes, [
            "reading.snssdk.com/reading/bookapi/video_tab/multi_video_model/v",
            "api5-normal-sinfonlineb.fqnovel.com/reading/bookapi/video_tab/multi_video_model/v",
            "api5-normal-sinfonlinea.fqnovel.com/reading/bookapi/video_tab/multi_video_model/v",
            "api5-normal.fqnovel.com/reading/bookapi/video_tab/multi_video_model/v",
            "reading.snssdk.com/reading/bookapi/video_tab/multi_video_model/v",
            "api5-normal-sinfonlineb.fqnovel.com/novel/player/multi_video_model/v1",
            "reading.snssdk.com/novel/player/video_model/v1",
            "api5-normal.fqnovel.com/novel/player/multi_video_model/v1"
        ])
        XCTAssertEqual(counts.webRequests, 0)
        let entry = try XCTUnwrap(recorder.entries.last)
        XCTAssertEqual(entry.stage, "播放取流 第184集")
        XCTAssertEqual(entry.errorCode, code)
        XCTAssertEqual(entry.status, 200)
        XCTAssertEqual(entry.bodyBytes, bytes)
        XCTAssertEqual(entry.contentType, nonUTF8 ? "application/x-protobuf" : "application/json")
        XCTAssertEqual(entry.contentEncoding, "br")
        XCTAssertEqual(entry.declaredBodyBytes, bytes)
        XCTAssertEqual(entry.host, "api5-normal.fqnovel.com")
        XCTAssertFalse(entry.url.contains("/player/\(seriesId)"))
        XCTAssertTrue(entry.suggestion.contains("手机热点"))
        let report = recorder.report
        XCTAssertTrue(report.contains(code))
        XCTAssertTrue(report.contains("接收正文字节数: \(bytes)"))
        XCTAssertTrue(report.contains("synthetic-playback-log"))
        XCTAssertFalse(report.contains("private-"))
        print("THL_OVERSEAS_RESPONSE code=\(code) bytes=\(bytes) upstreamRetained=true registrations=\(counts.registrations) modelRequests=\(counts.modelTimes.count)")
    }

    func testHTTP200EmptyBodyRetainsUpstreamAndDoesNotRefreshGuest() async throws {
        try await failure(nonUTF8: false, code: "EMPTY_RESPONSE", bytes: 0)
    }

    func testNonUTF8BodyKeepsHTTP200AndNonzeroByteCount() async throws {
        try await failure(nonUTF8: true, code: "RESPONSE_NOT_UTF8", bytes: 4)
    }

    func testAutomaticRecoveryUsesBackoffAndStopsAfterTwoRetries() async throws {
        PlaybackResponseFixtureProtocol.configure()
        let core = try bridge(SourceDiagnostics())
        let model = try model(core)
        defer { model.onDisappear() }
        await model.preparePlayback(episodeIndex: 1)
        let deadline = Date().addingTimeInterval(15)
        while model.errorMessage == nil, Date() < deadline { try await Task.sleep(nanoseconds: 50_000_000) }
        XCTAssertNotNil(model.errorMessage)
        XCTAssertTrue(model.errorMessage?.contains("EMPTY_RESPONSE") == true)
        let counts = PlaybackResponseFixtureProtocol.counts
        XCTAssertEqual(counts.registrations, 4)
        XCTAssertEqual(counts.modelTimes.count, 6)
        XCTAssertLessThanOrEqual(counts.legacyModels, 6)
        if counts.modelTimes.count == 6 {
            XCTAssertGreaterThanOrEqual(counts.modelTimes[2].timeIntervalSince(counts.modelTimes[0]), 0.95)
            XCTAssertGreaterThanOrEqual(counts.modelTimes[4].timeIntervalSince(counts.modelTimes[2]), 2.95)
        }
        XCTAssertNil(model.plan)
        XCTAssertFalse(model.isPlaying)
        XCTAssertFalse(model.isLoading)
        print("THL_OVERSEAS_BACKOFF automaticRetries=2 guestRegistrations=1 stopped=true")
    }

    func testOfficialPlaybackDoesNotInjectSharedCookieState() async throws {
        PlaybackResponseFixtureProtocol.configure()
        let cookie = try XCTUnwrap(HTTPCookie(properties: [.domain: ".fqnovel.com", .path: "/", .name: "THLSyntheticUnrelated", .value: "synthetic-unrelated-session"]))
        HTTPCookieStorage.shared.setCookie(cookie)
        defer { HTTPCookieStorage.shared.deleteCookie(cookie) }
        let config = URLSessionConfiguration.default
        config.protocolClasses = [PlaybackResponseFixtureProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let bridge = NativeBridge(baseDirectory: root, httpSession: session, diagnostics: SourceDiagnostics(), persistentDeviceSession: false, accountSnapshot: { (nil, 0) })
        do {
            _ = try await bridge.request(action: "resolve", payload: ["source": "hongguo", "drama": ["id": "hongguo:\(seriesId)"], "index": 1, "chapter": ["url": "https://hongguoduanju.com/player/\(seriesId)/\(videoId)"]])
            XCTFail("Synthetic empty result must remain a failure")
        } catch { XCTAssertEqual((error as NSError).userInfo["diagnosticCode"] as? String, "EMPTY_RESPONSE") }
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.implicitCookieRequests, 0)
    }

    func testDiagnosticPlaybackUsesBoundedRecoveryAndPreservesError() async throws {
        PlaybackResponseFixtureProtocol.configure()
        let core = try bridge(SourceDiagnostics())
        let start = Date()
        do {
            _ = try await SourceDiagnosticRunner.resolvePlayback(bridge: core, payload: ["source": "hongguo", "drama": ["id": "hongguo:\(seriesId)"], "index": 1, "chapter": ["url": "https://hongguoduanju.com/player/\(seriesId)/\(videoId)"]])
            XCTFail("Persistent empty responses must remain a diagnostic failure")
        } catch { XCTAssertEqual((error as NSError).userInfo["diagnosticCode"] as? String, "EMPTY_RESPONSE") }
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.registrations, 4)
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.modelTimes.count, 6)
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(start), 4)
    }

    func testLeavingPlayerCancelsPendingEmptyResponseRetry() async throws {
        PlaybackResponseFixtureProtocol.configure()
        let core = try bridge(SourceDiagnostics())
        let model = try model(core)
        await model.preparePlayback(episodeIndex: 1)
        model.onDisappear()
        try await Task.sleep(nanoseconds: 1_300_000_000)
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.modelTimes.count, 2)
        XCTAssertNil(model.player)
    }
}

private final class GuestTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value = Date().timeIntervalSince1970

    func now() -> TimeInterval { lock.withLock { value } }
    func advance(_ seconds: TimeInterval) { lock.withLock { value += seconds } }
}

@MainActor
final class SavedGuestPlaybackTests: XCTestCase {
    private var guestDefaults: UserDefaults!

    private func environment(mode: String, timeProvider: @escaping @Sendable () -> TimeInterval = { Date().timeIntervalSince1970 }) throws -> (NativeBridge, URLSession, URL, SourceDiagnostics) {
        let suite = "THLRedLook.SavedGuest." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        guestDefaults = defaults
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        defaults.set(#"{"device_id":"7335678901234567100","iid":"7335678901234567200","cdid":"11111111-1111-4111-8111-111111111111"}"#, forKey: "thl_tv_hongguo_device_session")
        defaults.set(timeProvider(), forKey: "thl_tv_hongguo_guest_created_at")
        defaults.removeObject(forKey: "thl_tv_hongguo_guest_recovery_v2_at")
        PlaybackResponseFixtureProtocol.configure(savedGuestMode: mode)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [PlaybackResponseFixtureProtocol.self]
        let session = URLSession(configuration: config)
        addTeardownBlock { session.invalidateAndCancel() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let recorder = SourceDiagnostics()
        return (NativeBridge(baseDirectory: root, httpSession: session, diagnostics: recorder, diagnosticContext: "缓存会话恢复", deviceDefaults: defaults, timeProvider: timeProvider, accountSnapshot: { (nil, 0) }), session, root, recorder)
    }

    private var payload: [String: Any] {
        ["source": "hongguo", "drama": ["id": "hongguo:7345678901234567123"], "index": 1, "chapter": ["url": "https://hongguoduanju.com/player/7345678901234567123/7345678901234568456"]]
    }

    func testEmptyResponsePreservesSavedGuestAndCanRecoverUnchanged() async throws {
        let (bridge, _, _, recorder) = try environment(mode: "empty")
        let saved = guestDefaults.string(forKey: "thl_tv_hongguo_device_session")
        guestDefaults.set(Data("history".utf8), forKey: "zgj_tv_history")
        guestDefaults.set(Data("favorites".utf8), forKey: "zgj_tv_followed_dramas")
        do { _ = try await bridge.request(action: "resolve", payload: payload); XCTFail("Empty response must stay visible") }
        catch { XCTAssertEqual((error as NSError).userInfo["diagnosticCode"] as? String, "EMPTY_RESPONSE") }
        XCTAssertEqual(guestDefaults.string(forKey: "thl_tv_hongguo_device_session"), saved)
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.registrations, 2)
        PlaybackResponseFixtureProtocol.acceptSavedGuest()
        let plan = try await bridge.request(action: "resolve", payload: payload)
        XCTAssertEqual(plan["quality"] as? Int, 1080)
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.registrations, 2)
        XCTAssertEqual(guestDefaults.data(forKey: "zgj_tv_history"), Data("history".utf8))
        XCTAssertEqual(guestDefaults.data(forKey: "zgj_tv_followed_dramas"), Data("favorites".utf8))
        XCTAssertFalse(recorder.entries.contains { $0.stage == "游客会话恢复" })
    }

    func testPersistentEmptyResponseCannotRepeatedlyReplaceGuest() async throws {
        let (bridge, session, root, recorder) = try environment(mode: "empty")
        let relaunched = NativeBridge(baseDirectory: root.appendingPathComponent("relaunch"), httpSession: session, diagnostics: recorder, deviceDefaults: guestDefaults, accountSnapshot: { (nil, 0) })
        for target in [bridge, bridge, relaunched] {
            do { _ = try await target.request(action: "resolve", payload: payload); XCTFail("Empty responses must remain errors") }
            catch { XCTAssertEqual((error as NSError).userInfo["diagnosticCode"] as? String, "EMPTY_RESPONSE") }
        }
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.registrations, 6)
        XCTAssertFalse(recorder.entries.contains { $0.stage == "游客会话恢复" })
    }

    func testLegacyRecoveryTimestampDoesNotCauseGuestReplacement() async throws {
        let (bridge, _, _, _) = try environment(mode: "empty")
        let saved = guestDefaults.string(forKey: "thl_tv_hongguo_device_session")
        guestDefaults.set(Date().timeIntervalSince1970 - 3600, forKey: "thl_tv_hongguo_guest_recovery_v2_at")
        do { _ = try await bridge.request(action: "resolve", payload: payload); XCTFail("Fixture must fail") }
        catch { XCTAssertEqual((error as NSError).userInfo["diagnosticCode"] as? String, "EMPTY_RESPONSE") }
        XCTAssertEqual(guestDefaults.string(forKey: "thl_tv_hongguo_device_session"), saved)
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.registrations, 2)
    }

    func testInheritedSavedGuestSurvivesTemporaryEmptyResponse() async throws {
        let (bridge, session, root, _) = try environment(mode: "empty")
        let defaults = try XCTUnwrap(guestDefaults)
        let registration = defaults.volatileDomain(forName: UserDefaults.registrationDomain)
        addTeardownBlock { defaults.setVolatileDomain(registration, forName: UserDefaults.registrationDomain) }
        let saved = try XCTUnwrap(defaults.string(forKey: "thl_tv_hongguo_device_session"))
        defaults.register(defaults: ["thl_tv_hongguo_device_session": saved])
        defaults.removeObject(forKey: "thl_tv_hongguo_device_session")
        do { _ = try await bridge.request(action: "resolve", payload: payload); XCTFail("Fixture must fail") } catch {}
        PlaybackResponseFixtureProtocol.acceptSavedGuest()
        let relaunched = NativeBridge(baseDirectory: root.appendingPathComponent("relaunch"), httpSession: session, deviceDefaults: defaults, accountSnapshot: { (nil, 0) })
        _ = try await relaunched.request(action: "resolve", payload: payload)
        XCTAssertEqual(defaults.string(forKey: "thl_tv_hongguo_device_session"), saved)
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.registrations, 2)
    }

    func testOfficialResetMasksInheritedGuestAndPreservesLibrary() async throws {
        let (bridge, _, _, _) = try environment(mode: "recover")
        let defaults = try XCTUnwrap(guestDefaults)
        let registration = defaults.volatileDomain(forName: UserDefaults.registrationDomain)
        addTeardownBlock { defaults.setVolatileDomain(registration, forName: UserDefaults.registrationDomain) }
        let stale = try XCTUnwrap(defaults.string(forKey: "thl_tv_hongguo_device_session"))
        defaults.register(defaults: ["thl_tv_hongguo_device_session": stale])
        defaults.set(Data("saved-history".utf8), forKey: "zgj_tv_history")
        defaults.set(Data("saved-follows".utf8), forKey: "zgj_tv_followed_dramas")
        let history = defaults.data(forKey: "zgj_tv_history")
        let follows = defaults.data(forKey: "zgj_tv_followed_dramas")
        _ = try await bridge.request(action: "jsSource.resetOfficial", payload: [:])
        XCTAssertEqual(defaults.string(forKey: "thl_tv_hongguo_device_session"), "")
        _ = try await bridge.request(action: "resolve", payload: payload)
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.registrations, 1)
        XCTAssertEqual(defaults.data(forKey: "zgj_tv_history"), history)
        XCTAssertEqual(defaults.data(forKey: "zgj_tv_followed_dramas"), follows)
    }

    func testActiveRegisteredGuestSurvivesEmptyAfterTenMinutes() async throws {
        let clock = GuestTestClock()
        let (bridge, _, _, recorder) = try environment(mode: "expiry", timeProvider: { clock.now() })
        guestDefaults.set("", forKey: "thl_tv_hongguo_device_session")
        _ = try await bridge.request(action: "resolve", payload: payload)
        let saved = guestDefaults.string(forKey: "thl_tv_hongguo_device_session")
        clock.advance(660)
        PlaybackResponseFixtureProtocol.expireRegisteredGuest()
        var refresh = payload
        refresh["avoidUrl"] = "https://fixture.qznovelvod.com/expired.mp4"
        let rotated = try await bridge.request(action: "resolve", payload: refresh)
        XCTAssertEqual(rotated["quality"] as? Int, 1080)
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.registrations, 2)
        let updatedSaved = guestDefaults.string(forKey: "thl_tv_hongguo_device_session") ?? ""
        XCTAssertNotEqual(updatedSaved, saved)
        XCTAssertTrue(updatedSaved.contains("7355678901234567100"))
        XCTAssertFalse(recorder.entries.contains { $0.stage == "游客会话恢复" })
    }

    func testPreviouslyWorkingGuestSurvivesTransientRejection() async throws {
        let clock = GuestTestClock()
        let (bridge, _, _, recorder) = try environment(mode: "expiry", timeProvider: { clock.now() })
        guestDefaults.set("", forKey: "thl_tv_hongguo_device_session")
        _ = try await bridge.request(action: "resolve", payload: payload)
        let saved = guestDefaults.string(forKey: "thl_tv_hongguo_device_session")
        clock.advance(30)
        PlaybackResponseFixtureProtocol.expireRegisteredGuest()
        var refresh = payload
        refresh["avoidUrl"] = "https://fixture.qznovelvod.com/expired.mp4"
        let rotated = try await bridge.request(action: "resolve", payload: refresh)
        XCTAssertEqual(rotated["quality"] as? Int, 1080)
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.registrations, 2)
        let updatedSaved = guestDefaults.string(forKey: "thl_tv_hongguo_device_session") ?? ""
        XCTAssertNotEqual(updatedSaved, saved)
        XCTAssertTrue(updatedSaved.contains("7355678901234567100"))
        XCTAssertFalse(recorder.entries.contains { $0.stage == "游客会话恢复" })
    }

    func testFreshGuestThatNeverPlayedDoesNotRepeatedlyRegister() async throws {
        let (bridge, _, _, recorder) = try environment(mode: "empty")
        guestDefaults.set("", forKey: "thl_tv_hongguo_device_session")
        do { _ = try await bridge.request(action: "resolve", payload: payload); XCTFail("Empty response must remain visible") }
        catch { XCTAssertEqual((error as NSError).userInfo["diagnosticCode"] as? String, "EMPTY_RESPONSE") }
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.registrations, 2)
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.modelRoutes.count, 8)
        XCTAssertFalse(recorder.entries.contains { $0.stage == "游客会话恢复" })
    }

    func testUpdatedGuestIsAdoptedBeforeRetryingAnUnsuccessfulContext() async throws {
        let (bridge, _, _, recorder) = try environment(mode: "empty")
        guestDefaults.set("", forKey: "thl_tv_hongguo_device_session")
        do { _ = try await bridge.request(action: "resolve", payload: payload); XCTFail("Initial fixture must fail") }
        catch { XCTAssertEqual((error as NSError).userInfo["diagnosticCode"] as? String, "EMPTY_RESPONSE") }
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.registrations, 2)
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.modelRoutes.count, 8)
        PlaybackResponseFixtureProtocol.acceptUpdatedGuest()
        guestDefaults.set(#"{"device_id":"7355678901234567100","iid":"7355678901234567200","cdid":"22222222-2222-4222-8222-222222222222"}"#, forKey: "thl_tv_hongguo_device_session")
        guestDefaults.set(Date().timeIntervalSince1970, forKey: "thl_tv_hongguo_guest_created_at")
        let plan = try await bridge.request(action: "resolve", payload: payload)
        XCTAssertEqual(plan["quality"] as? Int, 1080)
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.registrations, 2)
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.modelRoutes.count, 9)
        XCTAssertFalse(recorder.entries.contains { $0.stage == "游客会话恢复" })
    }

    func testUpdatedGuestPreservesSearchPaginationInExistingContext() async throws {
        let (bridge, _, _, recorder) = try environment(mode: "expiry")
        guestDefaults.set("", forKey: "thl_tv_hongguo_device_session")
        let first = try await bridge.request(action: "catalog", payload: ["source": "hongguo", "query": "合成剧", "page": 1])
        XCTAssertEqual(first["hasMore"] as? Bool, true)
        PlaybackResponseFixtureProtocol.acceptUpdatedGuest()
        guestDefaults.set(#"{"device_id":"7355678901234567100","iid":"7355678901234567200","cdid":"22222222-2222-4222-8222-222222222222"}"#, forKey: "thl_tv_hongguo_device_session")
        let plan = try await bridge.request(action: "resolve", payload: payload)
        XCTAssertEqual(plan["quality"] as? Int, 1080)
        let second = try await bridge.request(action: "catalog", payload: ["source": "hongguo", "query": "合成剧", "page": 2])
        XCTAssertEqual((second["items"] as? [[String: Any]])?.count, 1)
        XCTAssertEqual(PlaybackResponseFixtureProtocol.observedSearchOffsets, ["0", "0", "6"])
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.registrations, 1)
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.modelRoutes.count, 1)
        XCTAssertEqual(recorder.entries.filter { $0.stage == "游客会话同步" }.count, 1)
    }

    func testOlderPersistedGuestCannotRollBackCurrentContext() async throws {
        let clock = GuestTestClock()
        let (bridge, _, _, recorder) = try environment(mode: "expiry", timeProvider: { clock.now() })
        guestDefaults.set("", forKey: "thl_tv_hongguo_device_session")
        _ = try await bridge.request(action: "resolve", payload: payload)
        let initialCreated = clock.now()
        clock.advance(2)
        PlaybackResponseFixtureProtocol.acceptUpdatedGuest()
        guestDefaults.set(#"{"device_id":"7355678901234567100","iid":"7355678901234567200","cdid":"22222222-2222-4222-8222-222222222222"}"#, forKey: "thl_tv_hongguo_device_session")
        guestDefaults.set(clock.now(), forKey: "thl_tv_hongguo_guest_created_at")
        _ = try await bridge.request(action: "resolve", payload: payload)
        guestDefaults.set(#"{"device_id":"7335678901234567100","iid":"7335678901234567200"}"#, forKey: "thl_tv_hongguo_device_session")
        guestDefaults.set(initialCreated, forKey: "thl_tv_hongguo_guest_created_at")
        var fresh = payload
        fresh["avoidUrl"] = "https://fixture.qznovelvod.com/full.mp4"
        PlaybackResponseFixtureProtocol.rejectAllModels()
        do { _ = try await bridge.request(action: "resolve", payload: fresh); XCTFail("Fixture must fail") }
        catch { XCTAssertEqual((error as NSError).userInfo["diagnosticCode"] as? String, "EMPTY_RESPONSE") }
        PlaybackResponseFixtureProtocol.acceptUpdatedGuest()
        let plan = try await bridge.request(action: "resolve", payload: fresh)
        XCTAssertEqual(plan["quality"] as? Int, 1080)
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.registrations, 3)
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.modelRoutes.count, 15)
        XCTAssertEqual(recorder.entries.filter { $0.stage == "游客会话同步" }.count, 1)
    }

    func testInProgressRecoveryTombstoneCannotTriggerDuplicateRegistration() async throws {
        let (bridge, _, _, recorder) = try environment(mode: "recover")
        let defaults = try XCTUnwrap(guestDefaults)
        PlaybackResponseFixtureProtocol.afterFourthModel {
            defaults.set("", forKey: "thl_tv_hongguo_device_session")
            defaults.set(Date().timeIntervalSince1970, forKey: "thl_tv_hongguo_guest_recovery_v2_at")
        }
        let plan = try await bridge.request(action: "resolve", payload: payload)
        XCTAssertEqual(plan["quality"] as? Int, 1080)
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.registrations, 1)
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.modelRoutes.count, 9)
        XCTAssertFalse(recorder.entries.contains { $0.stage == "游客会话同步" })
    }

    func testCompletedTimestampWriteUpdatesCurrentContextDiagnostics() async throws {
        let clock = GuestTestClock()
        let (bridge, _, _, _) = try environment(mode: "empty", timeProvider: { clock.now() })
        guestDefaults.set("", forKey: "thl_tv_hongguo_device_session")
        do { _ = try await bridge.request(action: "resolve", payload: payload); XCTFail("Fixture must fail") }
        catch { XCTAssertEqual((error as NSError).userInfo["diagnosticCode"] as? String, "EMPTY_RESPONSE") }
        let initial = clock.now()
        clock.advance(10)
        guestDefaults.set(initial + 5, forKey: "thl_tv_hongguo_guest_created_at")
        do { _ = try await bridge.request(action: "resolve", payload: payload); XCTFail("Fixture must fail") }
        catch { XCTAssertTrue(((error as NSError).userInfo["diagnosticSession"] as? String ?? "").contains("创建距今：5秒")) }
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.registrations, 3)
    }

    func testValidModelIsReusedUntilPlayerRequestsFreshMedia() async throws {
        let (bridge, _, _, _) = try environment(mode: "restored")
        let first = try await bridge.request(action: "resolve", payload: payload)
        let initialCount = PlaybackResponseFixtureProtocol.counts.modelRoutes.count
        XCTAssertEqual(initialCount, 1)
        var quality = payload
        quality["quality"] = 720
        let reused = try await bridge.request(action: "resolve", payload: quality)
        XCTAssertEqual(reused["quality"] as? Int, 1080)
        XCTAssertEqual(reused["url"] as? String, first["url"] as? String)
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.modelRoutes.count, initialCount)
        var refresh = payload
        refresh["avoidUrl"] = first["url"]
        _ = try await bridge.request(action: "resolve", payload: refresh)
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.modelRoutes.count, initialCount + 1)
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.registrations, 0)
    }

    func testFailureReportsSessionAgeAndPriorSuccessfulPlayback() async throws {
        let (bridge, _, _, recorder) = try environment(mode: "restored")
        _ = try await bridge.request(action: "resolve", payload: payload)
        PlaybackResponseFixtureProtocol.configure(savedGuestMode: "empty")
        var refresh = payload
        refresh["avoidUrl"] = "https://fixture.qznovelvod.com/expired.mp4"
        do { _ = try await bridge.request(action: "resolve", payload: refresh); XCTFail("Empty responses must remain errors") }
        catch {
            let session = (error as NSError).userInfo["diagnosticSession"] as? String ?? ""
            XCTAssertTrue(session.contains("成功取流：1次"))
            XCTAssertFalse(session.contains("创建距今：未记录"))
        }
        XCTAssertTrue(try XCTUnwrap(recorder.entries.last).sessionStatus.contains("成功取流：1次"))
    }

    func testExplicitForbiddenResponseDoesNotReplaceSavedGuest() async throws {
        let (bridge, _, _, _) = try environment(mode: "forbidden")
        do { _ = try await bridge.request(action: "resolve", payload: payload); XCTFail("Explicit denial must be retained") }
        catch { XCTAssertEqual((error as NSError).userInfo["diagnosticCode"] as? String, "HTTP_403") }
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.registrations, 0)
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.modelRoutes.count, 1)
    }

    func testLoggedInAccountSharesRecoveredPlaybackDeviceAcrossBridgesWithoutMutatingAccountDevice() async throws {
        let suite = "THLRedLook.LoggedInSharedPlayback." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(#"{"device_id":"7995678901234567100","iid":"7995678901234567200"}"#, forKey: "thl_tv_hongguo_device_session")

        PlaybackResponseFixtureProtocol.configure(savedGuestMode: "recover")
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [PlaybackResponseFixtureProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }

        let accountDevice = [
            "device_id": "7335678901234567100",
            "iid": "7335678901234567200",
            "cdid": "11111111-1111-4111-8111-111111111111"
        ]
        let account = HongguoAccountRecord(
            id: "acc-shared-test",
            nickname: "测试账号",
            cookies: [HongguoCookie(name: "sessionid", value: "synthetic-active", domain: "snssdk.com", path: "/", expires: .distantFuture)],
            device: accountDevice
        )
        let cache = HongguoAccountPlaybackDeviceCache()
        let recorder = SourceDiagnostics()

        let mainBridge = NativeBridge(
            baseDirectory: root.appendingPathComponent("main"),
            httpSession: session,
            diagnostics: recorder,
            diagnosticContext: "日常使用",
            deviceDefaults: defaults,
            accountSnapshot: { (account, 1) },
            playbackDeviceCache: cache
        )
        let playbackBridge = NativeBridge(
            baseDirectory: root.appendingPathComponent("playback"),
            httpSession: session,
            diagnostics: recorder,
            diagnosticContext: "播放取流",
            deviceDefaults: defaults,
            accountSnapshot: { (account, 1) },
            playbackDeviceCache: cache
        )
        let preloadingBridge = NativeBridge(
            baseDirectory: root.appendingPathComponent("preload"),
            httpSession: session,
            diagnostics: recorder,
            diagnosticContext: "下一集预加载",
            deviceDefaults: defaults,
            accountSnapshot: { (account, 1) },
            playbackDeviceCache: cache
        )

        let first = try await playbackBridge.request(action: "resolve", payload: payload)
        XCTAssertEqual(first["quality"] as? Int, 1080)
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.registrations, 1)
        XCTAssertEqual(cache.device(accountId: "acc-shared-test", revision: 1)?["device_id"], "7345678901234567100")

        let preloaded = try await preloadingBridge.request(action: "resolve", payload: payload)
        XCTAssertEqual(preloaded["quality"] as? Int, 1080)
        XCTAssertEqual(PlaybackResponseFixtureProtocol.counts.registrations, 1)

        _ = try await mainBridge.request(action: "catalog", payload: ["source": "hongguo", "query": "合成剧", "page": 1])
        XCTAssertEqual(PlaybackResponseFixtureProtocol.observedSearchDeviceIds.last, "7335678901234567100")

        PlaybackResponseFixtureProtocol.setFailSearchWithRisk(true)
        do {
            _ = try await mainBridge.request(action: "catalog", payload: ["source": "hongguo", "query": "风险测试", "page": 1])
            XCTFail("Search rejection must surface error")
        } catch {}
        XCTAssertEqual(defaults.string(forKey: "thl_tv_hongguo_device_session"), #"{"device_id":"7995678901234567100","iid":"7995678901234567200"}"#)
        PlaybackResponseFixtureProtocol.setFailSearchWithRisk(false)
        _ = try await mainBridge.request(action: "catalog", payload: ["source": "hongguo", "query": "正常剧", "page": 1])
        XCTAssertEqual(PlaybackResponseFixtureProtocol.observedSearchDeviceIds.last, "7335678901234567100")

        PlaybackResponseFixtureProtocol.rejectAllModels()
        var refresh = payload
        refresh["avoidUrl"] = "https://fixture.qznovelvod.com/expired.mp4"
        do {
            _ = try await preloadingBridge.request(action: "resolve", payload: refresh)
            XCTFail("Empty responses must clear invalid shared playback device")
        } catch {}
        XCTAssertNil(cache.device(accountId: "acc-shared-test", revision: 1))
    }
}

private final class NetworkEgressFixtureProtocol: URLProtocol {
    static let lock = NSLock()
    private static var calls = 0
    private static var failPrimary = false
    static func configure(failPrimary: Bool) {
        lock.lock();defer { lock.unlock() }
        self.failPrimary = failPrimary; calls = 0
    }
    static var count: Int { lock.lock();defer { lock.unlock() };return calls }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        Self.lock.lock();Self.calls += 1;let fail = Self.failPrimary && request.url?.host == "api.ip.sb";Self.lock.unlock()
        let body = Data(#"{"ip":"203.0.113.23","country":"Synthetic Region","country_code":"TW","region":"Synthetic State","city":"Synthetic City","latitude":1,"cookie":"private-cookie"}"#.utf8)
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: fail ? 503 : 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor
final class NetworkEgressTests: XCTestCase {
    private func lookup() -> NetworkEgressLookup {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [NetworkEgressFixtureProtocol.self]
        let session = URLSession(configuration: config)
        addTeardownBlock { session.invalidateAndCancel() }
        return NetworkEgressLookup(session: session)
    }
    func testParsesIPv4AndIPv6WithoutUnrelatedResponseFields() throws {
        for ip in ["203.0.113.23", "2001:db8::23"] {
            let body = Data("{\"ip\":\"\(ip)\",\"country\":\"Synthetic Region\",\"country_code\":\"TW\",\"cookie\":\"private-cookie\"}".utf8)
            let value = try XCTUnwrap(NetworkEgressLookup.parse(body, provider: "IP.SB"))
            XCTAssertEqual(value.ip, ip)
            XCTAssertEqual(value.countryCode, "TW")
            XCTAssertTrue(value.reportLines.joined().contains("IP.SB"))
            XCTAssertFalse(value.reportLines.joined().contains("private-cookie"))
            XCTAssertTrue(value.reportLines.joined().contains("代理分流"))
        }
        XCTAssertNil(NetworkEgressLookup.parse(Data(#"{"ip":"invalid-address"}"#.utf8), provider: "Synthetic"))
        XCTAssertNil(NetworkEgressLookup.parse(Data(#"{"ip":"203.0.113.23","success":false}"#.utf8), provider: "Synthetic"))
    }
    func testProviderFallbackRetainsMatchingIPAndLocation() async {
        NetworkEgressFixtureProtocol.configure(failPrimary: true)
        let value = await lookup().lookup()
        XCTAssertEqual(value.ip, "203.0.113.23")
        XCTAssertEqual(value.countryCode, "TW")
        XCTAssertEqual(value.provider, "IPWho.is")
        XCTAssertEqual(NetworkEgressFixtureProtocol.count, 2)
    }
    func testReportIncludesIPProvenanceAndCoalescesRefresh() async {
        NetworkEgressFixtureProtocol.configure(failPrimary: false)
        let recorder = SourceDiagnostics()
        let lookup = lookup()
        async let first: Void = recorder.refreshNetworkEgress(using: lookup)
        async let second: Void = recorder.refreshNetworkEgress(using: lookup)
        _ = await (first, second)
        await recorder.refreshNetworkEgress(using: lookup)
        XCTAssertEqual(NetworkEgressFixtureProtocol.count, 1)
        let report = recorder.report
        XCTAssertTrue(report.contains("203.0.113.23"))
        XCTAssertTrue(report.contains("Synthetic Region"))
        XCTAssertTrue(report.contains("IP 检测时间"))
        XCTAssertFalse(report.contains("private-cookie"))
        XCTAssertTrue(recorder.entries.isEmpty)
    }
    func testLiveNetworkEgressLookup() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HONGGUO_LIVE"] == "1")
        let result = await NetworkEgressLookup().lookup()
        XCTAssertFalse(result.ip.isEmpty, result.error)
        XCTAssertFalse(result.countryCode.isEmpty)
        print("THL_EGRESS_LIVE validIP=\(!result.ip.isEmpty) countryCode=\(result.countryCode) provider=\(result.provider)")
    }

    func testCustomSourceDiagnosticsInspectRunnerAndReport() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let customScript = """
        var spider = {
            meta: { id: 'custom_drama', name: '第三方测试源', version: '2.1.0' },
            init: function() {},
            search: async function() {
                return {
                    list: [
                        { vod_id: 'upcoming_1', vod_name: '待上线预告', vod_remarks: '待上线', vod_episodes: 0, vod_release_status: 'upcoming' },
                        { vod_id: 'real_2', vod_name: '正常短剧', vod_remarks: '全30集', vod_episodes: 30 }
                    ],
                    hasMore: false
                };
            },
            detail: async function(id) {
                if (id === 'upcoming_1') return { vod_play_url: '' };
                return { vod_id: id, vod_play_url: '第1集$ep_001#第2集$ep_002' };
            },
            play: async function(flag, id) {
                return { url: 'https://stream.example.invalid/' + id + '.mp4', quality: 1080 };
            }
        };
        """
        let expectedSha = SourceDiagnostics.fingerprint(customScript)
        let recorder = SourceDiagnostics()
        let bridge = NativeBridge(baseDirectory: directory, diagnostics: recorder, diagnosticContext: "合成多源", persistentDeviceSession: false)
        _ = try await bridge.request(action: "jsSource.saveAndLoad", payload: [
            "script": customScript,
            "fileName": "custom_drama.js",
            "autoSelect": true
        ])

        let runner = await SourceDiagnosticRunner(
            bridgeProvider: { _, _ in bridge },
            activeSourceProvider: { "custom_drama" }
        )
        await runner.run(recorder: recorder)

        let resultText = await runner.result
        XCTAssertTrue(resultText.contains("检测完成（第三方测试源 (custom_drama)）"), resultText)
        XCTAssertEqual(recorder.activeSourceProfile?.sourceId, "custom_drama")
        XCTAssertEqual(recorder.activeSourceProfile?.sha256, expectedSha)
        XCTAssertEqual(recorder.sourceRuntimeStatus, "自定义 JS 运行正常")
        XCTAssertTrue(recorder.report.contains("第三方测试源 (custom_drama) v2.1.0 (自定义源)"))
        XCTAssertTrue(recorder.report.contains(expectedSha))
        XCTAssertTrue(recorder.qrText.contains("source=custom_drama"))
        XCTAssertTrue(recorder.qrText.contains("sha256=\(expectedSha.prefix(8))"))

        let missingRecorder = SourceDiagnostics()
        let emptyBridge = NativeBridge(baseDirectory: directory, diagnostics: missingRecorder, diagnosticContext: "无源诊断", persistentDeviceSession: false)
        let missingRunner = await SourceDiagnosticRunner(
            bridgeProvider: { _, _ in emptyBridge },
            activeSourceProvider: { "missing_plugin" }
        )
        await missingRunner.run(recorder: missingRecorder)
        let missingResult = await missingRunner.result
        XCTAssertTrue(missingResult.contains("尚未导入"), missingResult)
        XCTAssertTrue(missingRecorder.entries.contains { $0.failed && $0.errorCode == "SOURCE_UNAVAILABLE" })
        missingRecorder.updateActiveSourceProfile(ActiveSourceDiagnosticProfile())
        XCTAssertTrue(missingRecorder.report.contains("未内置 / 尚未导入数据源"))
        XCTAssertFalse(missingRecorder.report.contains("e3b0c44298fc"))
    }

    func testTabType11SectionDataAndHttpStatusFailure() {
        let entry = SourceDiagnosticEntry(context: "测试", stage: "搜索", status: 502)
        XCTAssertTrue(entry.failed)

        let recorder = SourceDiagnostics()
        let body = #"{"code":0,"search_tabs":[{"tab_type":11,"title":"综合","section_data":[{"cell_datas":[{"video_data":[{"series_id":"7345678901234567000","title":"合成剧"}]}]}]}]}"#
        recorder.record(url: URL(string: "https://reading.snssdk.com/reading/bookapi/search/tab/v?tab_type=11")!, context: "并行搜索", elapsedMs: 12, status: 200, body: body)
        XCTAssertFalse(recorder.entries.last?.failed ?? true)
    }
}
