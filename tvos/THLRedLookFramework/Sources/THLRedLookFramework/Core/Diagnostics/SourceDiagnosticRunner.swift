import Foundation

@MainActor
public final class SourceDiagnosticRunner: ObservableObject {
    public static let shared = SourceDiagnosticRunner()
    @Published public private(set) var running = false
    @Published public private(set) var result = "尚未检测"

    private let bridgeProvider: (SourceDiagnostics, String) -> NativeBridge
    private let activeSourceProvider: () async -> String

    public init(
        bridgeProvider: ((SourceDiagnostics, String) -> NativeBridge)? = nil,
        activeSourceProvider: (() async -> String)? = nil
    ) {
        self.bridgeProvider = bridgeProvider ?? { recorder, context in
            NativeBridge(diagnostics: recorder, diagnosticContext: context)
        }
        self.activeSourceProvider = activeSourceProvider ?? {
            JSSourceService.shared.activeSourceId
        }
    }

    public func run(recorder: SourceDiagnostics = .shared) async {
        guard !running else { return }
        running = true
        result = "正在检查：网络与DNS、JS脚本引擎、短剧搜索、详情与播放解析…"
        let context = "主动检测 " + ISO8601DateFormatter().string(from: Date())
        async let network: Void = recorder.refreshNetworkEgress(force: true)
        defer { running = false }

        let bridge = bridgeProvider(recorder, context)
        let activeIdFromService = await activeSourceProvider().trimmingCharacters(in: .whitespacesAndNewlines)

        var stage = "数据源初始化"
        let startedAt = Date()
        do {
            let initStarted = ProcessInfo.processInfo.systemUptime
            let inspect = try await bridge.request(
                action: "jsSource.inspect",
                payload: ["source": activeIdFromService]
            )
            let activeSource = (inspect["sourceId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let sourceName = (inspect["sourceName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? activeSource
            let sourceLabel = sourceName.isEmpty || sourceName == activeSource ? (activeSource.isEmpty ? "当前数据源" : activeSource) : "\(sourceName) (\(activeSource))"
            let sha = (inspect["sha256"] as? String) ?? ""
            let origin = (inspect["origin"] as? String) ?? "none"
            let runtimeReady = (inspect["runtimeReady"] as? Bool) ?? false

            guard !activeSource.isEmpty, origin != "none" else {
                throw NSError(domain: "SourceDiagnostic", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "当前未内置且尚未导入任何可用数据源，请先在「站源管理」中导入后重试",
                    "diagnosticCategory": DiagnosticCategory.configuration.rawValue,
                    "diagnosticCode": "SOURCE_UNAVAILABLE"
                ])
            }
            guard runtimeReady else {
                throw NSError(domain: "SourceDiagnostic", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "数据源「\(sourceLabel)」JS 脚本初始化失败，请检查脚本规范或导出诊断报告",
                    "diagnosticCategory": DiagnosticCategory.configuration.rawValue,
                    "diagnosticCode": "SOURCE_INIT_FAILED"
                ])
            }

            let shortSha = sha.isEmpty ? "未知" : String(sha.prefix(12))
            let signText: String = {
                if activeSource == "hongguo" {
                    let signReady = (inspect["signingBridgeReady"] as? Bool) ?? false
                    return signReady ? " · 签名桥接就绪" : " · 签名桥接未就绪"
                }
                return ""
            }()
            recorder.add(SourceDiagnosticEntry(
                context: context,
                stage: stage,
                elapsedMs: Int((ProcessInfo.processInfo.systemUptime - initStarted) * 1000),
                count: 1,
                sessionStatus: "\(sourceLabel) · SHA256 \(shortSha)\(signText)"
            ))

            stage = "搜索第一页"
            let searchStarted = ProcessInfo.processInfo.systemUptime
            let first = try await bridge.request(
                action: "catalog",
                payload: ["source": activeSource, "query": "短剧", "page": 1]
            )
            let items = first["items"] as? [[String: Any]] ?? []
            recorder.add(SourceDiagnosticEntry(
                context: context,
                stage: stage,
                elapsedMs: Int((ProcessInfo.processInfo.systemUptime - searchStarted) * 1000),
                count: items.count
            ))

            guard !items.isEmpty else {
                throw NSError(domain: "SourceDiagnostic", code: 3, userInfo: [
                    NSLocalizedDescriptionKey: "搜索返回空结果，未能验证分页与详情",
                    "diagnosticCategory": DiagnosticCategory.invalidResponse.rawValue,
                    "diagnosticCode": "SEARCH_EMPTY"
                ])
            }
            let more = first["hasMore"] as? Bool == true
            if more {
                stage = "搜索分页"
                let page2Started = ProcessInfo.processInfo.systemUptime
                let next = try await bridge.request(
                    action: "catalog",
                    payload: ["source": activeSource, "query": "短剧", "page": 2]
                )
                recorder.add(SourceDiagnosticEntry(
                    context: context,
                    stage: stage,
                    elapsedMs: Int((ProcessInfo.processInfo.systemUptime - page2Started) * 1000),
                    count: (next["items"] as? [Any])?.count ?? 0
                ))
            }

            let candidates = Self.selectDetailCandidates(from: items)
            var selectedDrama: [String: Any]?
            var selectedDetail: [String: Any]?
            var selectedChapter: [String: Any]?
            var lastDetailError: Error?

            stage = "详情解析"
            let detailStarted = ProcessInfo.processInfo.systemUptime
            for candidate in candidates.prefix(3) {
                do {
                    let detail = try await bridge.request(action: "detail", payload: ["source": activeSource, "drama": candidate])
                    if let chapters = detail["chapters"] as? [[String: Any]], let chapter = chapters.first {
                        selectedDrama = detail["drama"] as? [String: Any] ?? candidate
                        selectedDetail = detail
                        selectedChapter = chapter
                        break
                    }
                } catch {
                    lastDetailError = error
                }
            }

            guard let dramaForPlay = selectedDrama,
                  selectedDetail != nil,
                  let chapter = selectedChapter else {
                if let lastDetailError {
                    throw lastDetailError
                }
                throw NSError(domain: "SourceDiagnostic", code: 2, userInfo: [
                    NSLocalizedDescriptionKey: "详情接口未返回剧集章节列表",
                    "diagnosticCategory": DiagnosticCategory.invalidResponse.rawValue,
                    "diagnosticCode": "MISSING_EPISODE"
                ])
            }
            recorder.add(SourceDiagnosticEntry(
                context: context,
                stage: stage,
                elapsedMs: Int((ProcessInfo.processInfo.systemUptime - detailStarted) * 1000),
                count: 1,
                sessionStatus: "剧=\(dramaForPlay["sourceId"] as? String ?? "")，集=1"
            ))

            stage = "播放流解析"
            result = "搜索与详情已通过，正在检查所选分集的播放解析…"
            let playStarted = ProcessInfo.processInfo.systemUptime
            let plan = try await Self.resolvePlayback(
                bridge: bridge,
                payload: ["source": activeSource, "drama": dramaForPlay, "chapter": chapter, "index": 1]
            )
            guard let url = plan["url"] as? String, !url.isEmpty else {
                throw NSError(domain: "SourceDiagnostic", code: 4, userInfo: [
                    NSLocalizedDescriptionKey: "播放接口未返回可用地址",
                    "diagnosticCategory": DiagnosticCategory.invalidResponse.rawValue,
                    "diagnosticCode": "NO_STREAM_URL"
                ])
            }
            recorder.add(SourceDiagnosticEntry(
                context: context,
                stage: stage,
                elapsedMs: Int((ProcessInfo.processInfo.systemUptime - playStarted) * 1000),
                count: 1
            ))

            _ = startedAt
            result = "检测完成（\(sourceLabel)）：JS 引擎、搜索\(more ? "、分页" : "")、详情与播放解析通过"
        } catch {
            let nsErr = error as NSError
            let errorMsg = error.localizedDescription
            let cat: DiagnosticCategory
            let reason: String
            let advice: String
            if let rawCat = nsErr.userInfo["diagnosticCategory"] as? String,
               let parsedCat = DiagnosticCategory(rawValue: rawCat) {
                cat = parsedCat
                reason = errorMsg
                advice = (nsErr.userInfo["diagnosticAdvice"] as? String)
                    ?? SourceDiagnostics.advice(SourceDiagnosticEntry(context: context, stage: stage, category: cat, errorDetail: reason))
            } else {
                let isJS = errorMsg.contains("SyntaxError") || errorMsg.contains("ReferenceError") || errorMsg.contains("TypeError")
                let classified = SourceDiagnostics.classify(error: error, httpStatus: nil, body: nil, isJS: isJS)
                cat = classified.category
                reason = classified.reason
                advice = classified.suggestion
            }
            let url = nsErr.userInfo["diagnosticUrl"] as? String ?? ""
            let logId = nsErr.userInfo["diagnosticLogId"] as? String ?? ""
            let snippet = nsErr.userInfo["diagnosticSnippet"] as? String ?? ""
            let tabs = nsErr.userInfo["diagnosticTabs"] as? String ?? ""
            let session = nsErr.userInfo["diagnosticSession"] as? String ?? ""
            recorder.add(SourceDiagnosticEntry(
                context: context,
                stage: stage,
                host: URL(string: url)?.host ?? "",
                url: url,
                logId: logId,
                errorCode: (nsErr.userInfo["diagnosticCode"] as? String) ?? cat.tag,
                category: cat,
                errorDetail: reason,
                suggestion: advice,
                responseSnippet: snippet,
                searchTabsSummary: tabs,
                sessionStatus: session
            ))
            let passed = stage == "播放流解析" ? "搜索与详情已通过；所选分集" : ""
            result = "检测失败：" + passed + "【\(cat.tag)】\(stage) - \(reason)"
        }
        await network
    }

    static func selectDetailCandidates(from items: [[String: Any]]) -> [[String: Any]] {
        let preferred = items.filter { item in
            let releaseStatus = (item["releaseStatus"] as? String ?? "").lowercased()
            if releaseStatus == "upcoming" { return false }
            let episodes = item["episodes"] as? Int ?? 0
            return episodes > 0 || !releaseStatus.contains("待上线")
        }
        return preferred.isEmpty ? items : preferred
    }

    static func resolvePlayback(bridge: NativeBridge, payload: [String: Any]) async throws -> [String: Any] {
        var attempt = 0
        while true {
            try Task.checkCancellation()
            do { return try await bridge.request(action: "resolve", payload: payload) }
            catch {
                if error is CancellationError { throw error }
                attempt += 1
                let code = (error as NSError).userInfo["diagnosticCode"] as? String ?? ""
                guard let delay = PlaybackRetryPolicy.delay(code: code, attempt: attempt) else { throw error }
                try await Task.sleep(nanoseconds: delay)
            }
        }
    }
}
