import SwiftUI

/// 全站统一的无数据源纯净模式引导空白视图（Blank State）
public struct TVSourceBlankStateView: View {
    @EnvironmentObject private var jsService: JSSourceService
    @State private var showingImportAlert = false
    @State private var importURLString = ""
    @State private var isImporting = false
    @State private var alertMessage: String?

    public var onImportSuccess: (() -> Void)? = nil

    public init(onImportSuccess: (() -> Void)? = nil) {
        self.onImportSuccess = onImportSuccess
    }

    public var body: some View {
        VStack(spacing: 32) {
            Spacer()

            Image(systemName: "puzzlepiece.extension")
                .font(.system(size: 110))
                .foregroundColor(TVTheme.primary)

            VStack(spacing: 14) {
                Text("当前未添加数据源插件")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundColor(TVColors.textPrimary)

                #if THL_APPSTORE_NO_BUILTIN_SOURCE
                Text("当前未安装内置数据源，请通过网络链接\n导入兼容的 JS 数据源插件后开始使用。")
                    .font(.system(size: 22))
                    .foregroundColor(TVColors.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(6)
                #else
                Text("当前未激活数据源，可直接一键导入官方短剧源\n或添加自定义 JS 插件网络订阅。")
                    .font(.system(size: 22))
                    .foregroundColor(TVColors.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(6)
                #endif
            }

            HStack(spacing: 24) {
                #if !THL_APPSTORE_NO_BUILTIN_SOURCE
                TVButton(title: "导入官方数据源", icon: "sparkles.tv.fill", isProminent: true) {
                    Task {
                        isImporting = true
                        let success = await jsService.importBuiltInHongguoSource(autoSelect: true)
                        isImporting = false
                        if success {
                            onImportSuccess?()
                        } else {
                            alertMessage = "导入数据源失败，请重试。"
                        }
                    }
                }
                .frame(width: 320)
                #endif

                TVButton(title: "网络链接导入", icon: "link.badge.plus", isProminent: {
                    #if THL_APPSTORE_NO_BUILTIN_SOURCE
                    return true
                    #else
                    return false
                    #endif
                }()) {
                    showingImportAlert = true
                }
                .frame(width: 240)
            }
            .padding(.top, 20)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(
            Group {
                if showingImportAlert {
                    importAlertOverlay
                }
            }
        )
        .alert(isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Alert(
                title: Text("提示"),
                message: Text(alertMessage ?? ""),
                dismissButton: .default(Text("好的"))
            )
        }
    }

    private var importAlertOverlay: some View {
        ZStack {
            TVColors.black.opacity(0.85).ignoresSafeArea()

            VStack(spacing: 32) {
                Text("导入数据源插件")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundColor(TVColors.textPrimary)

                TextField("请输入 JS 插件链接 (URL)", text: $importURLString)
                    .frame(width: 600)
                    .font(.system(size: 24))

                if isImporting {
                    ProgressView("正在下载并校验插件...")
                        .font(.headline)
                        .foregroundColor(TVColors.textPrimary)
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
                                onImportSuccess?()
                            }
                        }
                    }
                    #endif

                    TVButton(title: "从 URL 导入", icon: "arrow.down.doc", isProminent: true) {
                        importPlugin()
                    }
                }
            }
            .padding(60)
            .background(TVColors.darkPlaceholderBg)
            .cornerRadius(24)
        }
    }

    private func importPlugin() {
        let trimmed = importURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isImporting = true
        Task {
            do {
                let success = try await jsService.importFromURL(trimmed, autoSelect: true)
                await MainActor.run {
                    isImporting = false
                    if success {
                        showingImportAlert = false
                        importURLString = ""
                        onImportSuccess?()
                    } else {
                        alertMessage = "导入插件失败，请检查脚本格式是否正确"
                    }
                }
            } catch {
                await MainActor.run {
                    isImporting = false
                    alertMessage = "导入失败：\(error.localizedDescription)"
                }
            }
        }
    }
}

#Preview {
    TVSourceBlankStateView()
        .environmentObject(JSSourceService.shared)
}
