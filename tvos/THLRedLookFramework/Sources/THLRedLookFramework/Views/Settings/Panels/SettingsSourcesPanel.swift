import SwiftUI

// MARK: - 站源管理与导入面板
public struct SettingsSourcesPanel: View {
    @EnvironmentObject private var jsService: JSSourceService
    @ObservedObject private var sourceDiagnostics = SourceDiagnostics.shared
    @Binding public var showingSourceDiagnostics: Bool
    @Binding public var saveNotice: String?
    public var resetGuideNotice: String? = nil
    public var focusResetTrigger: Int = 0
    public var onResetGuideDismissed: (() -> Void)? = nil

    @State private var showingImportAlert = false
    @State private var showingClearAllAlert = false
    @State private var importURLString = ""
    @State private var isImporting = false
    @State private var lastHandledResetTrigger = 0

    private enum SourcesFocus: Hashable {
        case diagnostics
        case resetOfficial
        case officialSource
        case importNetwork
        case clearAll
    }
    @FocusState private var focusedButton: SourcesFocus?

    public init(
        showingSourceDiagnostics: Binding<Bool>,
        saveNotice: Binding<String?>,
        resetGuideNotice: String? = nil,
        focusResetTrigger: Int = 0,
        onResetGuideDismissed: (() -> Void)? = nil
    ) {
        self._showingSourceDiagnostics = showingSourceDiagnostics
        self._saveNotice = saveNotice
        self.resetGuideNotice = resetGuideNotice
        self.focusResetTrigger = focusResetTrigger
        self.onResetGuideDismissed = onResetGuideDismissed
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            VStack(alignment: .leading, spacing: 6) {
                Text("站源管理")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundColor(TVColors.textPrimary)
                #if THL_APPSTORE_NO_BUILTIN_SOURCE
                Text("本版本不内置影视数据源，可自行通过网络链接导入兼容 JS 插件。")
                    .font(.subheadline)
                    .foregroundColor(TVColors.textSecondary)
                #else
                Text("配置并选择当前要使用的影视数据源。内置支持官方标准短剧源，也可导入自定义 JS 插件。")
                    .font(.subheadline)
                    .foregroundColor(TVColors.textSecondary)
                #endif
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("应用 " + SourceDiagnostics.version + " · " + sourceDiagnostics.activeSourceRevision)
                    .font(.system(size: 29)).accessibilityIdentifier("settings.sourceRevision")
                Text(sourceDiagnostics.activeSourceBundleStatus + " · " + sourceDiagnostics.sourceRuntimeStatus)
                    .font(.system(size: 25)).foregroundStyle(TVColors.secondary)
                    .accessibilityIdentifier("settings.sourceRuntime")
            }
            .task(id: jsService.activeSourceId) {
                _ = try? await NativeRepository.shared.jsSourceInspect(sourceId: jsService.activeSourceId)
            }

            #if !THL_APPSTORE_NO_BUILTIN_SOURCE
            if let resetGuideNotice, !resetGuideNotice.isEmpty {
                HStack(spacing: 16) {
                    Image(systemName: "arrow.counterclockwise.circle.fill")
                        .font(.system(size: 28))
                        .foregroundColor(TVColors.orange)
                    Text(resetGuideNotice)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundColor(TVColors.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 18)
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(TVColors.sourcePanelItemBg)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(TVColors.orange, lineWidth: 2)
                )
                .accessibilityIdentifier("settings.resetSourceGuideBanner")
            }
            #endif

            // 顶部操作栏
            HStack(spacing: 20) {
                TVButton(
                    title: "数据源诊断",
                    icon: "stethoscope",
                    isProminent: false,
                    isExternalFocused: focusedButton == .diagnostics
                ) {
                    showingSourceDiagnostics = true
                }
                .focused($focusedButton, equals: .diagnostics)
                .accessibilityIdentifier("settings.sourceDiagnostics")

                #if !THL_APPSTORE_NO_BUILTIN_SOURCE
                TVButton(
                    title: "重置数据源与凭证",
                    icon: "arrow.counterclockwise.circle.fill",
                    isProminent: resetGuideNotice != nil,
                    isExternalFocused: focusedButton == .resetOfficial
                ) {
                    onResetGuideDismissed?()
                    Task {
                        isImporting = true
                        let success = await jsService.resetOfficialSourceAndSession()
                        isImporting = false
                        if success {
                            saveNotice = "已成功重置官方数据源沙盒与会话凭证，已建立全新官方连接！"
                        } else {
                            saveNotice = "重置失败，请重试。"
                        }
                    }
                }
                .focused($focusedButton, equals: .resetOfficial)
                .accessibilityIdentifier("settings.resetSourceAndSession")

                let isHongguoInstalled = jsService.sources.contains(where: { ($0["id"] as? String) == "hongguo" })
                let isHongguoActive = jsService.activeSourceId == "hongguo"

                TVButton(
                    title: isHongguoInstalled ? (isHongguoActive ? "官方数据源 (已激活)" : "设为默认源") : "导入官方数据源",
                    icon: isHongguoActive ? "checkmark.circle.fill" : "sparkles.tv.fill",
                    isProminent: !isHongguoActive,
                    isExternalFocused: focusedButton == .officialSource
                ) {
                    Task {
                        isImporting = true
                        let success = await jsService.importBuiltInHongguoSource(autoSelect: true)
                        isImporting = false
                        if success {
                            saveNotice = "已成功导入官方免费短剧数据源，并默认设为当前激活源！"
                        } else {
                            saveNotice = "导入数据源失败，请重试。"
                        }
                    }
                }
                .focused($focusedButton, equals: .officialSource)
                .accessibilityIdentifier("settings.officialSource")
                #endif

                TVButton(
                    title: "网络链接导入",
                    icon: "plus.app.fill",
                    isProminent: {
                        #if THL_APPSTORE_NO_BUILTIN_SOURCE
                        return true
                        #else
                        return false
                        #endif
                    }(),
                    isExternalFocused: focusedButton == .importNetwork
                ) {
                    showingImportAlert = true
                }
                .focused($focusedButton, equals: .importNetwork)
                .accessibilityIdentifier("settings.importNetworkSource")

                let hasCustomSources: Bool = {
                    #if THL_APPSTORE_NO_BUILTIN_SOURCE
                    return !jsService.sources.isEmpty
                    #else
                    return jsService.sources.contains(where: { (($0["id"] as? String) ?? "").lowercased() != "hongguo" })
                    #endif
                }()
                if hasCustomSources {
                    TVButton(
                        title: {
                            #if THL_APPSTORE_NO_BUILTIN_SOURCE
                            return "清空数据源"
                            #else
                            return "清空自定义源"
                            #endif
                        }(),
                        icon: "trash.circle.fill",
                        isProminent: false,
                        isExternalFocused: focusedButton == .clearAll
                    ) {
                        showingClearAllAlert = true
                    }
                    .focused($focusedButton, equals: .clearAll)
                    .accessibilityIdentifier("settings.clearAllSources")
                }

                Spacer()
            }
            .focusSection()
            .padding(.bottom, 16)
            
            Text("已安装插件列表")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(TVColors.textPrimary)
            
            if jsService.sources.isEmpty {
                VStack(alignment: .leading, spacing: 16) {
                    #if THL_APPSTORE_NO_BUILTIN_SOURCE
                    Text("暂无已导入的数据源。请点击「网络链接导入」添加您的自定义 JS 数据源插件。")
                        .font(.system(size: 16))
                        .foregroundColor(TVColors.textSecondary)

                    TVButton(title: "网络链接导入", icon: "plus.app.fill", isProminent: true) {
                        showingImportAlert = true
                    }
                    #else
                    Text("暂无任何数据源。推荐立即导入官方标准数据源，即刻开启全量短剧在线播放体验。")
                        .font(.system(size: 16))
                        .foregroundColor(TVColors.textSecondary)

                    TVButton(title: "立即导入官方数据源", icon: "sparkles.tv.fill", isProminent: true) {
                        Task {
                            isImporting = true
                            let success = await jsService.importBuiltInHongguoSource(autoSelect: true)
                            isImporting = false
                            if success {
                                saveNotice = "已成功导入官方免费短剧数据源，并默认设为当前激活源！"
                            }
                        }
                    }
                    #endif
                }
                .padding(24)
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(TVColors.sourcePanelItemBg)
                )
            } else {
                VStack(spacing: 18) {
                    ForEach(jsService.sources.indices, id: \.self) { index in
                        let src = jsService.sources[index]
                        let id = src["id"] as? String ?? ""
                        let name = src["name"] as? String ?? "Unknown"
                        let version = id == "hongguo" ? (SourceDiagnostics.sourceManifest["sourceVersion"] ?? (src["version"] as? String ?? "")) : (src["version"] as? String ?? "")
                        let author = src["author"] as? String ?? "Unknown"
                        let isActive = jsService.activeSourceId == id
                        
                        JSSourcePluginCard(
                            id: id,
                            name: name,
                            version: version,
                            author: author,
                            isActive: isActive,
                            onSelect: {
                                Task {
                                    await jsService.setActiveSource(id)
                                    saveNotice = "已切换激活：\(name)"
                                }
                            },
                            onRemove: {
                                Task {
                                    let ok = await jsService.removeSource(id)
                                    await MainActor.run {
                                        if ok {
                                            saveNotice = "已成功删除数据源：\(name)"
                                        } else {
                                            saveNotice = "删除数据源失败，请重试。"
                                        }
                                    }
                                }
                            }
                        )
                    }
                }
            }
        }
        .overlay(
            Group {
                if showingImportAlert {
                    importAlertOverlay
                }
            }
        )
        .onAppear {
            focusResetButtonIfNeeded()
        }
        .onChange(of: focusResetTrigger) { _, _ in
            focusResetButtonIfNeeded()
        }
        .alert("清空自定义数据源", isPresented: $showingClearAllAlert) {
            Button("取消", role: .cancel) {}
            Button("全部清空", role: .destructive) {
                Task {
                    let ok = await jsService.clearAllSources()
                    await MainActor.run {
                        if ok {
                            #if THL_APPSTORE_NO_BUILTIN_SOURCE
                            saveNotice = "已成功清空所有自定义数据源。"
                            #else
                            saveNotice = "已成功清空所有自定义数据源，并重置为官方默认源。"
                            #endif
                        } else {
                            saveNotice = "清空数据源失败，请重试。"
                        }
                    }
                }
            }
        } message: {
            #if THL_APPSTORE_NO_BUILTIN_SOURCE
            Text("确定要清空所有已导入的数据源吗？此操作不可撤销。")
            #else
            Text("确定要清空所有自定义导入的 JS 数据源吗？官方内置数据源将保留，此操作不可撤销。")
            #endif
        }
    }

    private var importAlertOverlay: some View {
        ZStack {
            TVColors.black.opacity(0.65).ignoresSafeArea()
            
            VStack(spacing: 32) {
                Text("添加网络订阅链接")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundColor(TVColors.textPrimary)
                
                TextField("请输入 JS 插件链接 (URL) 或口令", text: $importURLString)
                    .frame(width: 600)
                    .font(.system(size: 24))
                
                #if !THL_APPSTORE_NO_BUILTIN_SOURCE
                Text("提示：导入官方数据源时将默认自动选中并激活")
                    .font(.system(size: 16))
                    .foregroundColor(TVColors.textSecondary)
                #endif

                if isImporting {
                    ProgressView()
                }
                
                HStack(spacing: 24) {
                    TVButton(title: "取消", icon: "xmark") {
                        showingImportAlert = false
                    }

                    #if !THL_APPSTORE_NO_BUILTIN_SOURCE
                    TVButton(title: "直接导入内置官方源", icon: "sparkles.tv.fill") {
                        Task {
                            isImporting = true
                            let success = await jsService.importBuiltInHongguoSource(autoSelect: true)
                            isImporting = false
                            showingImportAlert = false
                            if success {
                                saveNotice = "已成功导入官方免费短剧数据源，并默认设为当前激活源！"
                            }
                        }
                    }
                    #endif
                    
                    TVButton(title: "立即导入", icon: "arrow.down.doc", isProminent: true) {
                        importPlugin()
                    }
                }
            }
            .padding(60)
            .background(TVColors.darkPlaceholderBg)
            .cornerRadius(24)
        }
    }

    private func focusResetButtonIfNeeded() {
        #if !THL_APPSTORE_NO_BUILTIN_SOURCE
        guard focusResetTrigger > 0, focusResetTrigger != lastHandledResetTrigger, resetGuideNotice != nil else { return }
        lastHandledResetTrigger = focusResetTrigger
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            focusedButton = .resetOfficial
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            if resetGuideNotice != nil && focusedButton == nil {
                focusedButton = .resetOfficial
            }
        }
        #endif
    }

    private func importPlugin() {
        guard !importURLString.isEmpty else { return }
        isImporting = true
        Task {
            do {
                let success = try await jsService.importFromURL(importURLString, autoSelect: true)
                if success {
                    await MainActor.run {
                        isImporting = false
                        showingImportAlert = false
                        importURLString = ""
                        saveNotice = "插件导入成功，已默认选择激活！"
                    }
                }
            } catch {
                await MainActor.run {
                    isImporting = false
                    saveNotice = "导入失败：\(error.localizedDescription)"
                }
            }
        }
    }
}

#Preview {
    struct PreviewWrapper: View {
        @State var showingDiag = false
        @State var notice: String? = nil
        var body: some View {
            SettingsSourcesPanel(
                showingSourceDiagnostics: $showingDiag,
                saveNotice: $notice
            )
            .environmentObject(JSSourceService.shared)
            .padding(50)
            .background(TVColors.background)
        }
    }
    return PreviewWrapper()
}
