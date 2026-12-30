import SwiftUI

// MARK: - 缓存与存储管理面板
public struct SettingsStoragePanel: View {
    @State private var storageInfo: [String: Any]? = nil
    @State private var isLoading = false
    @State private var errorMessage: String? = nil
    @State private var saveNotice: String? = nil

    private let gridColumns = [
        GridItem(.flexible(), spacing: 20),
        GridItem(.flexible(), spacing: 20)
    ]

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            VStack(alignment: .leading, spacing: 8) {
                Text("缓存与存储管理")
                    .font(.system(size: 38, weight: .bold))
                    .foregroundColor(TVColors.textPrimary)
                Text("查看当前设备缓存占用、剩余磁盘空间及沙盒存储目录路径。")
                    .font(.system(size: 20))
                    .foregroundColor(TVColors.textSecondary)
            }

            if isLoading {
                ProgressView()
                    .padding(.top, 40)
            } else if let error = errorMessage {
                Text("无法获取存储信息：\(error)")
                    .foregroundColor(TVColors.red)
                    .padding(.top, 40)
            } else if let info = storageInfo {
                let bytes = info["bytes"] as? Int ?? 0
                let imageBytes = info["imageBytes"] as? Int ?? 0
                let free = info["free"] as? Int ?? -1
                let files = info["files"] as? Int ?? 0
                let imageFiles = info["imageFiles"] as? Int ?? 0
                let directory = info["directory"] as? String ?? ""

                LazyVGrid(columns: gridColumns, spacing: 20) {
                    StorageInfoCard(
                        title: "已使用缓存空间",
                        value: "\(formatBytes(bytes))（图片 \(formatBytes(imageBytes))）",
                        icon: "internaldrive.fill"
                    )
                    StorageInfoCard(title: "设备可用剩余空间", value: formatBytes(free), icon: "externaldrive.badge.checkmark")
                    StorageInfoCard(
                        title: "缓存文件数量",
                        value: "\(files) 个（图片 \(imageFiles) 个）",
                        icon: "doc.on.doc.fill"
                    )
                    StorageInfoCard(title: "本地沙盒存储路径", value: directory, icon: "folder.fill")
                }
                .frame(maxWidth: .infinity)
            }

            // 缓存维护与清理操作区
            VStack(alignment: .leading, spacing: 16) {
                Text("缓存与空间维护")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(TVColors.textPrimary)

                HStack(spacing: 20) {
                    TVButton(title: "清理图片缓存", icon: "photo.on.rectangle.angled", isProminent: false) {
                        clearImageCacheOnly()
                    }
                    .accessibilityIdentifier("settings.storage.clearImageCache")

                    TVButton(title: "清理全部缓存", icon: "trash.fill", isProminent: false) {
                        clearAllCaches()
                    }
                    .accessibilityIdentifier("settings.storage.clearCache")

                    TVButton(title: "重新统计", icon: "arrow.triangle.2.circlepath", isProminent: false) {
                        loadStorageInfo()
                    }
                }
            }
            .padding(.top, 12)

            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            loadStorageInfo()
        }
        .alert(isPresented: Binding(
            get: { saveNotice != nil },
            set: { if !$0 { saveNotice = nil } }
        )) {
            Alert(title: Text("提示"), message: Text(saveNotice ?? ""), dismissButton: .default(Text("好的")))
        }
    }

    private func clearImageCacheOnly() {
        Task {
            let result = await Task.detached(priority: .utility) {
                let before = TVImageCacheService.shared.diskCacheStats()
                await TVImageCacheService.shared.clearCache()
                return before
            }.value
            await MainActor.run {
                saveNotice = "图片缓存已清理（释放 \(formatBytes(result.bytes))，共 \(result.files) 个文件）"
                loadStorageInfo()
            }
        }
    }

    private func clearAllCaches() {
        Task {
            let result = await Task.detached(priority: .utility) {
                await TVImageCacheService.shared.clearAllMediaCaches()
            }.value
            await MainActor.run {
                saveNotice = "缓存已清理（图片 \(result.imageFiles) 个文件，播放切片 \(result.sliceFiles) 个文件）"
                loadStorageInfo()
            }
        }
    }

    private func loadStorageInfo() {
        isLoading = true
        errorMessage = nil
        Task {
            let info = await Task.detached(priority: .utility) {
                TVImageCacheService.shared.storageSummary()
            }.value
            await MainActor.run {
                self.storageInfo = info
                self.isLoading = false
            }
        }
    }

    private func formatBytes(_ bytes: Int) -> String {
        if bytes < 0 { return "暂不可用" }
        if bytes < 1024 * 1024 { return String(format: "%.1f KB", Double(bytes) / 1024) }
        if bytes < 1024 * 1024 * 1024 { return String(format: "%.1f MB", Double(bytes) / (1024 * 1024)) }
        return String(format: "%.2f GB", Double(bytes) / (1024 * 1024 * 1024))
    }
}

#Preview {
    SettingsStoragePanel()
        .padding(50)
        .background(TVColors.background)
}
