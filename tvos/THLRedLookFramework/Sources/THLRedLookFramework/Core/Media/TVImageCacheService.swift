import Foundation
import Kingfisher

public final class TVImageCacheService: @unchecked Sendable {
    public static let shared = TVImageCacheService()

    public static let defaultMemoryCostLimit = 64 * 1024 * 1024
    public static let defaultMemoryCountLimit = 200
    public static let defaultDiskSizeLimit: UInt = 128 * 1024 * 1024
    public static let defaultDiskExpirationDays = 14
    public static let defaultDownloadTimeout: TimeInterval = 15.0

    private let lock = NSLock()
    private var configured = false

    private init() {}

    public var isRemoteImagesDisabled: Bool {
        ProcessInfo.processInfo.environment["DISABLE_REMOTE_IMAGES"] == "1"
    }

    public func configureIfNeeded() {
        lock.lock()
        let alreadyConfigured = configured
        if !alreadyConfigured {
            configured = true
        }
        lock.unlock()
        guard !alreadyConfigured else { return }

        let cache = ImageCache.default
        cache.memoryStorage.config.totalCostLimit = Self.defaultMemoryCostLimit
        cache.memoryStorage.config.countLimit = Self.defaultMemoryCountLimit
        cache.diskStorage.config.sizeLimit = Self.defaultDiskSizeLimit
        cache.diskStorage.config.expiration = .days(Self.defaultDiskExpirationDays)
        KingfisherManager.shared.downloader.downloadTimeout = Self.defaultDownloadTimeout
    }

    public func normalizeURL(_ raw: String?, respectEnvironmentToggle: Bool = true) -> URL? {
        if respectEnvironmentToggle && isRemoteImagesDisabled {
            return nil
        }
        guard var trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        if trimmed.hasPrefix("//") {
            trimmed = "https:" + trimmed
        }
        let candidate: URL?
        if let direct = URL(string: trimmed) {
            candidate = direct
        } else if let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) {
            candidate = URL(string: encoded)
        } else {
            candidate = nil
        }
        guard let url = candidate,
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty else {
            return nil
        }
        return url
    }

    public func diskCacheStats(cache: ImageCache = .default) -> (bytes: Int, files: Int, directory: String) {
        configureIfNeeded()
        let dirURL = cache.diskStorage.directoryURL
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: dirURL,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return (0, 0, dirURL.path)
        }
        var totalBytes = 0
        var totalFiles = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true else {
                continue
            }
            totalFiles += 1
            totalBytes += values.fileSize ?? 0
        }
        return (totalBytes, totalFiles, dirURL.path)
    }

    public func clearCache(cache: ImageCache = .default) async {
        configureIfNeeded()
        cache.clearMemoryCache()
        await withCheckedContinuation { continuation in
            cache.clearDiskCache {
                continuation.resume()
            }
        }
    }

    public func storageSummary(cache: ImageCache = .default) -> [String: Any] {
        let imageStats = diskCacheStats(cache: cache)
        let fm = FileManager.default
        let sliceDirs: [URL] = [
            fm.temporaryDirectory,
            fm.urls(for: .cachesDirectory, in: .userDomainMask).first
        ].compactMap { $0 }

        var sliceBytes = 0
        var sliceFiles = 0
        for dir in sliceDirs {
            if let items = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]
            ) {
                for item in items where isPlaybackTempFile(item) {
                    guard let values = try? item.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                          values.isRegularFile == true else { continue }
                    sliceFiles += 1
                    sliceBytes += values.fileSize ?? 0
                }
            }
        }

        let cachesPath = fm.urls(for: .cachesDirectory, in: .userDomainMask).first?.path ?? imageStats.directory
        var freeBytes = -1
        if let rootURL = fm.urls(for: .cachesDirectory, in: .userDomainMask).first,
           let cap = try? rootURL.resourceValues(forKeys: [.volumeAvailableCapacityKey]),
           let regular = cap.volumeAvailableCapacity {
            freeBytes = regular
        } else if let attrs = try? fm.attributesOfFileSystem(forPath: cachesPath),
                  let freeNumber = attrs[.systemFreeSize] as? NSNumber {
            freeBytes = freeNumber.intValue
        }

        return [
            "bytes": imageStats.bytes + sliceBytes,
            "imageBytes": imageStats.bytes,
            "imageFiles": imageStats.files,
            "sliceBytes": sliceBytes,
            "sliceFiles": sliceFiles,
            "files": imageStats.files + sliceFiles,
            "free": freeBytes,
            "directory": cachesPath
        ]
    }

    public func clearAllMediaCaches(cache: ImageCache = .default) async -> (imageFiles: Int, sliceFiles: Int) {
        let beforeImages = diskCacheStats(cache: cache).files
        await clearCache(cache: cache)

        let fm = FileManager.default
        let dirs: [URL] = [
            fm.temporaryDirectory,
            fm.urls(for: .cachesDirectory, in: .userDomainMask).first
        ].compactMap { $0 }
        var clearedSlices = 0
        for dir in dirs {
            if let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                for item in items where isPlaybackTempFile(item) {
                    if (try? fm.removeItem(at: item)) != nil {
                        clearedSlices += 1
                    }
                }
            }
        }
        return (beforeImages, clearedSlices)
    }

    private func isPlaybackTempFile(_ url: URL) -> Bool {
        url.pathExtension == "ts" || url.pathExtension == "tmp" || url.lastPathComponent.hasPrefix("hls_")
    }
}
