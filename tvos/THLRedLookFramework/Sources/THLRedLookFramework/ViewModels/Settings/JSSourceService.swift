import Foundation

@MainActor
public final class JSSourceService: ObservableObject {
    public static let shared = JSSourceService()

    @Published public private(set) var sources: [[String: Any]] = []
    @Published public private(set) var activeSourceId: String = "hongguo"

    private let repository = NativeRepository.shared
    private var initializationTask: Task<Void, Never>?

    private init() {
        #if THL_APPSTORE_NO_BUILTIN_SOURCE
        let saved = LocalStore.shared.currentSourceId
        self.activeSourceId = saved
        self.sources = []
        #else
        let saved = LocalStore.shared.currentSourceId
        let initial = saved.isEmpty ? "hongguo" : saved
        self.activeSourceId = initial
        self.sources = [[
            "id": "hongguo",
            "name": "官方内置",
            "version": "1.0.0",
            "author": "THL"
        ]]
        #endif
    }

    public func initialize() async {
        if let task = initializationTask {
            await task.value
            return
        }
        let task = Task { await initializeSources() }
        initializationTask = task
        await task.value
        initializationTask = nil
    }

    private func initializeSources() async {
        // 1. 优先快速获取已安装源（毫秒级）
        if let list = try? await repository.jsSourceList(), !list.isEmpty {
            self.sources = list
        } else {
            _ = try? await repository.jsSourceScan()
            if let list = try? await repository.jsSourceList(), !list.isEmpty {
                self.sources = list
            }
        }

        #if !THL_APPSTORE_NO_BUILTIN_SOURCE
        // 2. 检查是否包含官方内置源，若缺失或内置脚本已更新（且本地版本不高于内置）则刷新导入
        if let installed = self.sources.first(where: { ($0["id"] as? String) == "hongguo" }) {
            let builtIn = BuiltInHongguoJSContent
            if !builtIn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let installedVersion = (installed["version"] as? String) ?? ""
                let builtInVersion = Self.extractScriptVersion(builtIn)
                let inspect = try? await repository.jsSourceInspect(sourceId: "hongguo")
                let installedHash = (inspect?["sha256"] as? String) ?? ""
                let builtInHash = SourceDiagnostics.fingerprint(builtIn)
                let keepCustomNewer = !installedVersion.isEmpty && !builtInVersion.isEmpty
                    && Self.isVersionNewer(installedVersion, than: builtInVersion)
                if !keepCustomNewer && (installedHash.isEmpty || installedHash != builtInHash) {
                    let prevActive = (try? await repository.jsSourceGetActive()) ?? self.activeSourceId
                    let keepActive = !prevActive.isEmpty && prevActive != "hongguo"
                    _ = await importBuiltInHongguoSource(autoSelect: !keepActive)
                    if keepActive {
                        await setActiveSource(prevActive)
                    }
                }
            }
        } else {
            _ = await importBuiltInHongguoSource(autoSelect: true)
        }
        #endif

        await refresh()

        #if !THL_APPSTORE_NO_BUILTIN_SOURCE
        if self.activeSourceId.isEmpty {
            await setActiveSource("hongguo")
        }
        #endif
    }

    public func refresh() async {
        if let list = try? await repository.jsSourceList() {
            self.sources = list
        }
        if self.sources.isEmpty {
            self.activeSourceId = ""
            LocalStore.shared.setSource("")
            return
        }
        if let active = try? await repository.jsSourceGetActive(), !active.isEmpty {
            if self.sources.contains(where: { ($0["id"] as? String) == active }) {
                self.activeSourceId = active
                LocalStore.shared.setSource(active)
            } else if self.sources.contains(where: { ($0["id"] as? String) == "hongguo" }) {
                self.activeSourceId = "hongguo"
                LocalStore.shared.setSource("hongguo")
            } else if let firstId = self.sources.first?["id"] as? String {
                self.activeSourceId = firstId
                LocalStore.shared.setSource(firstId)
            } else {
                self.activeSourceId = ""
                LocalStore.shared.setSource("")
            }
        } else if self.sources.contains(where: { ($0["id"] as? String) == "hongguo" }) {
            // 优先默认激活官方源
            self.activeSourceId = "hongguo"
            LocalStore.shared.setSource("hongguo")
        } else if let firstId = self.sources.first?["id"] as? String {
            self.activeSourceId = firstId
            LocalStore.shared.setSource(firstId)
        } else {
            self.activeSourceId = ""
            LocalStore.shared.setSource("")
        }
    }

    public func setActiveSource(_ id: String) async {
        let ok = (try? await repository.jsSourceSetActive(sourceId: id)) ?? false
        if ok {
            self.activeSourceId = id
            LocalStore.shared.setSource(id)
            await refresh()
        }
    }

    /// 导入官方规范的内置免费短剧数据源，导入时默认选中该数据源
    @discardableResult
    public func importBuiltInHongguoSource(autoSelect: Bool = true) async -> Bool {
        #if THL_APPSTORE_NO_BUILTIN_SOURCE
        return false
        #else
        let script = BuiltInHongguoJSContent
        let ok = (try? await repository.jsSourceSaveAndLoad(script: script, fileName: "hongguo.js", autoSelect: autoSelect)) ?? false
        if ok {
            await refresh()
            if autoSelect || self.activeSourceId.isEmpty {
                await setActiveSource("hongguo")
            }
        }
        return ok
        #endif
    }

    public func importFromURL(_ urlString: String, autoSelect: Bool = true) async throws -> Bool {
        let trimmedInput = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedString = THLRedLookSDK.resolveSourceAlias(trimmedInput) ?? trimmedInput
        guard let url = URL(string: resolvedString), url.scheme != nil else {
            throw NSError(domain: "JSSource", code: 400, userInfo: [NSLocalizedDescriptionKey: "无效的 URL 链接或口令"])
        }
        
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let httpResp = response as? HTTPURLResponse, (200...299).contains(httpResp.statusCode) else {
            throw NSError(domain: "JSSource", code: 500, userInfo: [NSLocalizedDescriptionKey: "无法下载脚本文件：网络错误"])
        }
        
        guard let script = String(data: data, encoding: .utf8) else {
            throw NSError(domain: "JSSource", code: 500, userInfo: [NSLocalizedDescriptionKey: "无法解析脚本文件：非 UTF8 编码"])
        }
        
        let fileName = url.lastPathComponent.isEmpty ? "imported_plugin.js" : url.lastPathComponent
        let ok = try await repository.jsSourceSaveAndLoad(script: script, fileName: fileName, autoSelect: autoSelect)
        
        if ok {
            await refresh()
            let active = (try? await repository.jsSourceGetActive()) ?? ""
            let fileId = fileName.replacingOccurrences(of: ".js", with: "")
            if autoSelect || fileId == "hongguo" || active == "hongguo" || self.activeSourceId.isEmpty {
                let targetId: String
                if !active.isEmpty, self.sources.contains(where: { ($0["id"] as? String) == active }) {
                    targetId = active
                } else if self.sources.contains(where: { ($0["id"] as? String) == fileId }) {
                    targetId = fileId
                } else if self.sources.contains(where: { ($0["id"] as? String) == "hongguo" }) {
                    targetId = "hongguo"
                } else {
                    targetId = self.sources.first?["id"] as? String ?? ""
                }
                if !targetId.isEmpty {
                    await setActiveSource(targetId)
                }
            }
        }
        return ok
    }

    @discardableResult
    public func removeSource(_ id: String) async -> Bool {
        #if !THL_APPSTORE_NO_BUILTIN_SOURCE
        guard id.lowercased() != "hongguo" else { return false }
        #endif
        let ok = (try? await repository.jsSourceRemove(sourceId: id)) ?? false
        await refresh()
        #if !THL_APPSTORE_NO_BUILTIN_SOURCE
        if self.activeSourceId == id || self.activeSourceId.isEmpty {
            await setActiveSource("hongguo")
        }
        #endif
        return ok
    }

    @discardableResult
    public func clearAllSources() async -> Bool {
        let ok = (try? await repository.jsSourceClearAll()) ?? false
        await refresh()
        #if !THL_APPSTORE_NO_BUILTIN_SOURCE
        await setActiveSource("hongguo")
        #endif
        return ok
    }

    public var hasOfficialAccountCapability: Bool {
        #if THL_APPSTORE_NO_BUILTIN_SOURCE
        return sources.contains { ($0["id"] as? String)?.lowercased() == "hongguo" }
        #else
        return true
        #endif
    }

    @discardableResult
    public func resetOfficialSourceAndSession() async -> Bool {
        #if THL_APPSTORE_NO_BUILTIN_SOURCE
        return false
        #else
        let ok = (try? await repository.jsSourceResetOfficial()) ?? false
        await refresh()
        await setActiveSource("hongguo")
        return ok
        #endif
    }

    private static let scriptVersionRegex = try? NSRegularExpression(pattern: #"\bversion\s*:\s*["']([^"']+)["']"#)
    private static let semverRegex = try? NSRegularExpression(pattern: #"^(\d{1,9})\.(\d{1,9})\.(\d{1,9})(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$"#)

    static func extractScriptVersion(_ script: String) -> String {
        guard let regex = scriptVersionRegex,
              let match = regex.firstMatch(in: script, range: NSRange(script.startIndex..., in: script)),
              let range = Range(match.range(at: 1), in: script) else {
            return ""
        }
        return String(script[range])
    }

    static func isVersionNewer(_ candidate: String, than baseline: String) -> Bool {
        guard candidate.count <= 128, baseline.count <= 128,
              let regex = semverRegex,
              let a = regex.firstMatch(in: candidate, range: NSRange(candidate.startIndex..., in: candidate)),
              let b = regex.firstMatch(in: baseline, range: NSRange(baseline.startIndex..., in: baseline)) else {
            return false
        }
        for index in 1...3 {
            guard let ra = Range(a.range(at: index), in: candidate),
                  let rb = Range(b.range(at: index), in: baseline),
                  let va = Int(candidate[ra]),
                  let vb = Int(baseline[rb]) else {
                return false
            }
            if va != vb { return va > vb }
        }
        let ap = Range(a.range(at: 4), in: candidate).map { String(candidate[$0]) }
        let bp = Range(b.range(at: 4), in: baseline).map { String(baseline[$0]) }
        if ap == nil || bp == nil { return ap == nil && bp != nil }
        let ai = ap!.split(separator: ".").map(String.init)
        let bi = bp!.split(separator: ".").map(String.init)
        for index in 0..<min(ai.count, bi.count) {
            let left = ai[index]
            let right = bi[index]
            if left == right { continue }
            let leftNum = Int(left)
            let rightNum = Int(right)
            if (leftNum != nil) != (rightNum != nil) { return leftNum == nil }
            if let ln = leftNum, let rn = rightNum {
                if ln != rn { return ln > rn }
            } else {
                return left > right
            }
        }
        return ai.count > bi.count
    }
}

/// 官方数据源脚本内容
/// 优先从 App Bundle 动态读取，开发/测试期回退直接读取工程目录中的 assets/sources/hongguo.js，避免硬编码重复
public var BuiltInHongguoJSContent: String {
    #if THL_APPSTORE_NO_BUILTIN_SOURCE
    return ""
    #else
    // 1. 优先从 App Bundle 资源中读取
    if let url = Bundle.main.url(forResource: "hongguo", withExtension: "js"),
       let content = try? String(contentsOf: url, encoding: .utf8),
       !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return content
    }

    // 2. 检查 Bundle 根目录资源
    let bundleFile = URL(fileURLWithPath: Bundle.main.bundlePath).appendingPathComponent("hongguo.js")
    if let content = try? String(contentsOf: bundleFile, encoding: .utf8),
       !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return content
    }

    // 3. 模拟器/测试/本地调试回退：向上定位工程根目录中的 assets/sources/hongguo.js 动态读取
    var probeDir = URL(fileURLWithPath: #file).deletingLastPathComponent()
    for _ in 0..<8 {
        let candidate = probeDir.appendingPathComponent("assets/sources/hongguo.js")
        if let content = try? String(contentsOf: candidate, encoding: .utf8),
           !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return content
        }
        let parent = probeDir.deletingLastPathComponent()
        if parent.path == probeDir.path { break }
        probeDir = parent
    }

    return ""
    #endif
}
