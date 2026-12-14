import AVFoundation
import AVKit
import AVRouting
import CarPlay
import CoreMedia
import Flutter
import MediaPlayer
import UIKit

struct CarPlayDramaItem: Equatable {
  let id: String
  let source: String
  let title: String
  let cover: String
  let category: String
  let episodes: Int
  let summary: String
  let rawPayload: [String: Any]

  static func == (lhs: CarPlayDramaItem, rhs: CarPlayDramaItem) -> Bool {
    lhs.id == rhs.id &&
      lhs.source == rhs.source &&
      lhs.title == rhs.title &&
      lhs.cover == rhs.cover &&
      lhs.category == rhs.category &&
      lhs.episodes == rhs.episodes
  }

  init?(dict: [String: Any]) {
    guard let id = dict["id"] as? String, !id.isEmpty,
          let title = dict["title"] as? String, !title.isEmpty else {
      return nil
    }
    self.id = id
    self.source = dict["source"] as? String ?? "hongguo"
    self.title = title
    self.cover = (dict["cover"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    self.category = dict["category"] as? String ?? ""
    self.episodes = (dict["episodes"] as? NSNumber)?.intValue ?? 0
    self.summary = dict["description"] as? String ?? ""
    self.rawPayload = dict
  }

  var subtitleText: String {
    var parts: [String] = []
    if !category.isEmpty {
      parts.append(category)
    }
    if episodes > 0 {
      parts.append("共 \(episodes) 集")
    }
    if parts.isEmpty {
      return summary.isEmpty ? "短剧" : summary
    }
    return parts.joined(separator: " · ")
  }
}

struct CarPlayWatchItem {
  let drama: CarPlayDramaItem
  let episode: Int
  let position: Double
  let duration: Double

  init?(dict: [String: Any]) {
    guard let dramaDict = dict["drama"] as? [String: Any],
          let drama = CarPlayDramaItem(dict: dramaDict) else {
      return nil
    }
    let ep = (dict["episode"] as? NSNumber)?.intValue ?? 1
    self.drama = drama
    self.episode = max(1, ep)
    self.position = max(0, (dict["position"] as? NSNumber)?.doubleValue ?? 0)
    self.duration = max(0, (dict["duration"] as? NSNumber)?.doubleValue ?? 0)
  }

  var progressText: String {
    if duration > 1 {
      let posLabel = CarPlayTimeFormatter.format(seconds: position)
      let durLabel = CarPlayTimeFormatter.format(seconds: duration)
      return "看到第 \(episode) 集 · \(posLabel) / \(durLabel)"
    }
    return "看到第 \(episode) 集"
  }
}

struct CarPlayOfflineItem {
  let drama: CarPlayDramaItem
  let downloadedCount: Int
  let firstEpisode: Int

  init?(dict: [String: Any]) {
    guard let dramaDict = dict["drama"] as? [String: Any],
          let drama = CarPlayDramaItem(dict: dramaDict) else {
      return nil
    }
    self.drama = drama
    self.downloadedCount = max(1, (dict["downloadedCount"] as? NSNumber)?.intValue ?? 1)
    self.firstEpisode = max(1, (dict["firstEpisode"] as? NSNumber)?.intValue ?? 1)
  }
}

struct CarPlayEpisodeItem: Equatable {
  let number: Int
  let title: String
  let downloaded: Bool

  init?(dict: [String: Any]) {
    let number = (dict["number"] as? NSNumber)?.intValue ?? 0
    guard number > 0 else { return nil }
    self.number = number
    let rawTitle = (dict["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    self.title = rawTitle.isEmpty ? "第 \(number) 集" : rawTitle
    self.downloaded = (dict["downloaded"] as? Bool) == true
  }

  var displayLabel: String {
    if title.contains("第") && title.contains("集") {
      return title
    }
    return "第 \(number) 集 · \(title)"
  }
}

struct CarPlayCategoryItem: Equatable {
  let id: String
  let name: String

  init?(dict: [String: Any]) {
    let rawName = (dict["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !rawName.isEmpty else { return nil }
    self.id = (dict["id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    self.name = rawName
  }
}

struct CarPlayDashboardPayload {
  var ready: Bool = false
  var locked: Bool = false
  var sourceName: String = "糖葫芦Haw"
  var history: [CarPlayWatchItem] = []
  var recommendations: [CarPlayDramaItem] = []
  var recommendPage: Int = 1
  var recommendHasMore: Bool = false
  var recommendCategory: String = ""
  var categories: [CarPlayCategoryItem] = []
  var favorites: [CarPlayDramaItem] = []
  var offlineDramas: [CarPlayOfflineItem] = []

  init() {}

  init(dict: [String: Any]) {
    self.ready = (dict["ready"] as? Bool) ?? false
    self.locked = (dict["locked"] as? Bool) ?? false
    let source = (dict["sourceName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    self.sourceName = source.isEmpty ? "糖葫芦Haw" : source
    self.history = (dict["history"] as? [[String: Any]] ?? []).compactMap(CarPlayWatchItem.init)
    self.recommendations = (dict["recommendations"] as? [[String: Any]] ?? []).compactMap(CarPlayDramaItem.init)
    self.recommendPage = max(1, (dict["recommendPage"] as? NSNumber)?.intValue ?? 1)
    self.recommendHasMore = (dict["recommendHasMore"] as? Bool) ?? false
    self.recommendCategory = (dict["recommendCategory"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    self.categories = (dict["categories"] as? [[String: Any]] ?? []).compactMap(CarPlayCategoryItem.init)
    self.favorites = (dict["favorites"] as? [[String: Any]] ?? []).compactMap(CarPlayDramaItem.init)
    self.offlineDramas = (dict["offlineDramas"] as? [[String: Any]] ?? []).compactMap(CarPlayOfflineItem.init)
  }
}

struct CarPlayDramaDetailPayload {
  let drama: CarPlayDramaItem
  let watchedEpisode: Int
  let watchedPosition: Double
  let watchedDuration: Double
  let episodes: [CarPlayEpisodeItem]

  init?(dict: [String: Any], fallbackDrama: CarPlayDramaItem) {
    let parsedDrama = (dict["drama"] as? [String: Any]).flatMap(CarPlayDramaItem.init) ?? fallbackDrama
    let episodes = (dict["episodes"] as? [[String: Any]] ?? []).compactMap(CarPlayEpisodeItem.init)
    guard !episodes.isEmpty else { return nil }
    self.drama = parsedDrama
    self.watchedEpisode = (dict["watchedEpisode"] as? NSNumber)?.intValue ?? 0
    self.watchedPosition = max(0, (dict["watchedPosition"] as? NSNumber)?.doubleValue ?? 0)
    self.watchedDuration = max(0, (dict["watchedDuration"] as? NSNumber)?.doubleValue ?? 0)
    self.episodes = episodes
  }
}

struct CarPlayResolvedPlayback {
  let url: URL
  let headers: [String: String]
  let local: Bool
  let drama: CarPlayDramaItem
  let episodeNumber: Int
  let episodeTitle: String
  let resumePosition: Double
  let autoAdvance: Bool
  let speed: Float
  let episodes: [CarPlayEpisodeItem]

  init?(dict: [String: Any], fallbackDrama: CarPlayDramaItem) {
    guard let rawUrl = dict["url"] as? String else { return nil }
    let trimmed = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    let parsedUrl: URL?
    if trimmed.hasPrefix("file://") {
      parsedUrl = URL(string: trimmed) ?? URL(fileURLWithPath: String(trimmed.dropFirst(7)))
    } else if trimmed.hasPrefix("/") {
      parsedUrl = URL(fileURLWithPath: trimmed)
    } else {
      parsedUrl = URL(string: trimmed)
    }
    guard let url = parsedUrl else { return nil }

    self.url = url
    self.headers = dict["headers"] as? [String: String] ?? [:]
    self.local = (dict["local"] as? Bool) == true
    self.drama = (dict["drama"] as? [String: Any]).flatMap(CarPlayDramaItem.init) ?? fallbackDrama
    self.episodeNumber = max(1, (dict["episodeNumber"] as? NSNumber)?.intValue ?? 1)
    let epTitle = (dict["episodeTitle"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    self.episodeTitle = epTitle.isEmpty ? "第 \(episodeNumber) 集" : epTitle
    self.resumePosition = max(0, (dict["resumePosition"] as? NSNumber)?.doubleValue ?? 0)
    self.autoAdvance = (dict["autoAdvance"] as? Bool) ?? true
    let rawSpeed = (dict["speed"] as? NSNumber)?.floatValue ?? 1.0
    self.speed = rawSpeed.isFinite && rawSpeed > 0 ? min(max(rawSpeed, 0.5), 3.0) : 1.0
    self.episodes = (dict["episodes"] as? [[String: Any]] ?? []).compactMap(CarPlayEpisodeItem.init)
  }
}

enum CarPlayTimeFormatter {
  static func format(seconds: Double) -> String {
    guard seconds.isFinite && seconds > 0 else { return "00:00" }
    let total = Int(seconds.rounded(.down))
    let hours = total / 3600
    let mins = (total % 3600) / 60
    let secs = total % 60
    if hours > 0 {
      return String(format: "%d:%02d:%02d", hours, mins, secs)
    }
    return String(format: "%02d:%02d", mins, secs)
  }
}

enum CarPlayEpisodeChunker {
  struct RangeBucket: Equatable {
    let title: String
    let episodes: [CarPlayEpisodeItem]
  }

  static func requiresRangeBuckets(totalEpisodes: Int, maxItemLimit: Int, reservedTopItems: Int = 1) -> Bool {
    let available = max(1, maxItemLimit - reservedTopItems)
    return totalEpisodes > available
  }

  static func buildBuckets(
    episodes: [CarPlayEpisodeItem],
    bucketSize: Int = 20,
    maxBuckets: Int = 24
  ) -> [RangeBucket] {
    guard !episodes.isEmpty else { return [] }
    let safeMax = max(1, maxBuckets)
    let dynamicSize = max(bucketSize, Int(ceil(Double(episodes.count) / Double(safeMax))))
    var buckets: [RangeBucket] = []
    var index = 0
    while index < episodes.count {
      let end = min(index + dynamicSize, episodes.count)
      let slice = Array(episodes[index..<end])
      if let first = slice.first, let last = slice.last {
        let title = first.number == last.number
          ? "第 \(first.number) 集"
          : "第 \(first.number) - \(last.number) 集"
        buckets.append(RangeBucket(title: title, episodes: slice))
      }
      index = end
    }
    return buckets
  }
}

enum CarPlayCardGridLayout {
  static func maxElementsPerRowItem(
    supportsMultipleLines: Bool,
    systemGridLimit: Int = Int(CPMaximumNumberOfGridImages)
  ) -> Int {
    if supportsMultipleLines {
      return max(4, systemGridLimit)
    }
    return max(2, systemGridLimit)
  }

  static func rowItemBudget(
    totalCount: Int,
    maxItemBudget: Int,
    elementsPerRowItem: Int
  ) -> Int {
    let safeBudget = max(1, maxItemBudget)
    let safePerItem = max(1, elementsPerRowItem)
    let canOverflow = totalCount > (safeBudget * safePerItem)
    return max(1, canOverflow && safeBudget > 1 ? safeBudget - 1 : safeBudget)
  }
}

@MainActor
final class CarPlayCoverLoader {
  static let shared = CarPlayCoverLoader()

  var syntheticOnlyMode = false
  private let cache = NSCache<NSString, UIImage>()
  private var inFlight = Set<String>()
  private var failed = Set<String>()
  private var notifyTask: Task<Void, Never>?
  private let session: URLSession = {
    let config = URLSessionConfiguration.default
    config.timeoutIntervalForRequest = 8
    config.timeoutIntervalForResource = 15
    config.httpMaximumConnectionsPerHost = 4
    return URLSession(configuration: config)
  }()

  private init() {
    cache.countLimit = 96
  }

  func clearCache() {
    cache.removeAllObjects()
    failed.removeAll()
    session.configuration.urlCache?.removeAllCachedResponses()
  }

  func cachedImage(for rawCover: String, requestIfMissing: Bool = true) -> UIImage? {
    if syntheticOnlyMode {
      return nil
    }
    let key = rawCover.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !key.isEmpty else { return nil }
    if let hit = cache.object(forKey: key as NSString) {
      return hit
    }
    if key.hasPrefix("/") {
      if let local = UIImage(contentsOfFile: key) {
        cache.setObject(local, forKey: key as NSString)
        return local
      }
      return nil
    }
    if key.hasPrefix("file://"), let fileUrl = URL(string: key), fileUrl.isFileURL {
      if let local = UIImage(contentsOfFile: fileUrl.path) {
        cache.setObject(local, forKey: key as NSString)
        return local
      }
      return nil
    }
    guard requestIfMissing, !failed.contains(key), !inFlight.contains(key),
          let url = URL(string: key),
          let scheme = url.scheme?.lowercased(),
          scheme == "http" || scheme == "https" else {
      return nil
    }
    inFlight.insert(key)
    var request = URLRequest(url: url)
    request.setValue(
      "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148",
      forHTTPHeaderField: "User-Agent"
    )
    let sessionRef = session
    Task.detached(priority: .utility) {
      var decoded: UIImage?
      if let (data, resp) = try? await sessionRef.data(for: request),
         (resp as? HTTPURLResponse)?.statusCode ?? 200 < 400,
         !data.isEmpty {
        decoded = UIImage(data: data)
      }
      await MainActor.run {
        CarPlayCoverLoader.shared.completeFetch(key: key, image: decoded)
      }
    }
    return nil
  }

  private func completeFetch(key: String, image: UIImage?) {
    inFlight.remove(key)
    guard let image else {
      failed.insert(key)
      return
    }
    cache.setObject(image, forKey: key as NSString)
    notifyTask?.cancel()
    notifyTask = Task { @MainActor in
      try? await Task.sleep(nanoseconds: 220_000_000)
      guard !Task.isCancelled else { return }
      CarPlayCoordinator.shared.handleCoverArtworkLoaded(for: key, image: image)
    }
  }
}

enum CarPlayArtworkFactory {
  private static let palettes: [(UIColor, UIColor)] = [
    (UIColor(red: 0.82, green: 0.14, blue: 0.20, alpha: 1.0), UIColor(red: 0.34, green: 0.05, blue: 0.10, alpha: 1.0)),
    (UIColor(red: 0.86, green: 0.34, blue: 0.12, alpha: 1.0), UIColor(red: 0.38, green: 0.10, blue: 0.08, alpha: 1.0)),
    (UIColor(red: 0.18, green: 0.44, blue: 0.84, alpha: 1.0), UIColor(red: 0.08, green: 0.16, blue: 0.38, alpha: 1.0)),
    (UIColor(red: 0.14, green: 0.58, blue: 0.44, alpha: 1.0), UIColor(red: 0.06, green: 0.24, blue: 0.20, alpha: 1.0)),
    (UIColor(red: 0.56, green: 0.24, blue: 0.78, alpha: 1.0), UIColor(red: 0.22, green: 0.08, blue: 0.36, alpha: 1.0)),
  ]

  static func cardTintColor(accentIndex: Int) -> UIColor {
    let pair = palettes[abs(accentIndex) % palettes.count]
    return pair.1.withAlphaComponent(0.94)
  }

  static func makePosterCardImage(
    cover: UIImage?,
    title: String,
    badgeText: String,
    footerText: String?,
    size: CGSize,
    scale: CGFloat = 2.0,
    accentIndex: Int = 0
  ) -> UIImage {
    let safeWidth = max(72, size.width.isFinite && size.width > 0 ? size.width : 160)
    let safeHeight = max(72, size.height.isFinite && size.height > 0 ? size.height : 160)
    let targetSize = CGSize(width: safeWidth, height: safeHeight)
    let pair = palettes[abs(accentIndex) % palettes.count]
    let format = UIGraphicsImageRendererFormat()
    format.scale = max(1.0, scale)
    format.opaque = false
    let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)

    return renderer.image { ctx in
      let rect = CGRect(origin: .zero, size: targetSize)
      let radius = min(targetSize.width, targetSize.height) * 0.12
      let clipPath = UIBezierPath(roundedRect: rect, cornerRadius: radius)
      clipPath.addClip()

      if let cover, cover.size.width > 1, cover.size.height > 1 {
        let imgRatio = cover.size.width / cover.size.height
        let boxRatio = targetSize.width / targetSize.height
        var drawRect = rect
        if imgRatio > boxRatio {
          let scaledWidth = targetSize.height * imgRatio
          drawRect = CGRect(
            x: (targetSize.width - scaledWidth) * 0.5,
            y: 0,
            width: scaledWidth,
            height: targetSize.height
          )
        } else {
          let scaledHeight = targetSize.width / imgRatio
          drawRect = CGRect(
            x: 0,
            y: (targetSize.height - scaledHeight) * 0.25,
            width: targetSize.width,
            height: scaledHeight
          )
        }
        cover.draw(in: drawRect)

        if let overlay = CGGradient(
          colorsSpace: CGColorSpaceCreateDeviceRGB(),
          colors: [
            UIColor.black.withAlphaComponent(0.18).cgColor,
            UIColor.clear.cgColor,
            UIColor.black.withAlphaComponent(footerText == nil ? 0.35 : 0.78).cgColor,
          ] as CFArray,
          locations: [0.0, 0.45, 1.0]
        ) {
          ctx.cgContext.drawLinearGradient(
            overlay,
            start: CGPoint(x: 0, y: 0),
            end: CGPoint(x: 0, y: targetSize.height),
            options: []
          )
        }
      } else {
        if let gradient = CGGradient(
          colorsSpace: CGColorSpaceCreateDeviceRGB(),
          colors: [pair.0.cgColor, pair.1.cgColor] as CFArray,
          locations: [0.0, 1.0]
        ) {
          ctx.cgContext.drawLinearGradient(
            gradient,
            start: CGPoint.zero,
            end: CGPoint(x: targetSize.width, y: targetSize.height),
            options: []
          )
        } else {
          pair.0.setFill()
          ctx.fill(rect)
        }

        let glowRect = CGRect(
          x: targetSize.width * 0.35,
          y: -targetSize.height * 0.2,
          width: targetSize.width * 0.9,
          height: targetSize.height * 0.7
        )
        UIColor.white.withAlphaComponent(0.10).setFill()
        UIBezierPath(ovalIn: glowRect).fill()

        let padding = max(8, targetSize.width * 0.08)
        let titleFontSize = max(12, min(18, targetSize.width * 0.115))
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .left
        paragraph.lineBreakMode = .byTruncatingTail
        paragraph.lineSpacing = 2

        let titleAttrs: [NSAttributedString.Key: Any] = [
          .font: UIFont.systemFont(ofSize: titleFontSize, weight: .bold),
          .foregroundColor: UIColor.white,
          .paragraphStyle: paragraph,
        ]
        let topOffset = badgeText.isEmpty ? padding : min(targetSize.height * 0.28, 30)
        let bottomReserve: CGFloat = (footerText != nil) ? 24 : padding
        let textBox = CGRect(
          x: padding,
          y: topOffset,
          width: max(20, targetSize.width - padding * 2),
          height: max(20, targetSize.height - topOffset - bottomReserve)
        )
        (title as NSString).draw(
          with: textBox,
          options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
          attributes: titleAttrs,
          context: nil
        )
      }

      let pad = max(6, targetSize.width * 0.06)
      if !badgeText.isEmpty {
        let badgeFont = UIFont.systemFont(ofSize: max(9, min(12, targetSize.width * 0.075)), weight: .semibold)
        let badgeAttrs: [NSAttributedString.Key: Any] = [
          .font: badgeFont,
          .foregroundColor: UIColor.white,
        ]
        let textSize = (badgeText as NSString).size(withAttributes: badgeAttrs)
        let pillW = min(targetSize.width - pad * 2, textSize.width + 12)
        let pillH = textSize.height + 5
        let pillRect = CGRect(x: pad, y: pad, width: pillW, height: pillH)
        UIColor.black.withAlphaComponent(0.56).setFill()
        UIBezierPath(roundedRect: pillRect, cornerRadius: pillH * 0.5).fill()
        (badgeText as NSString).draw(
          in: CGRect(x: pillRect.minX + 6, y: pillRect.minY + 2.5, width: pillW - 12, height: textSize.height + 1),
          withAttributes: badgeAttrs
        )
      }

      if let footerText, !footerText.isEmpty {
        let footerFont = UIFont.systemFont(ofSize: max(9, min(11.5, targetSize.width * 0.072)), weight: .medium)
        let pStyle = NSMutableParagraphStyle()
        pStyle.lineBreakMode = .byTruncatingTail
        let footerAttrs: [NSAttributedString.Key: Any] = [
          .font: footerFont,
          .foregroundColor: UIColor(white: 0.95, alpha: 1.0),
          .paragraphStyle: pStyle,
        ]
        let textH = footerFont.lineHeight
        let footerRect = CGRect(
          x: pad,
          y: targetSize.height - textH - pad * 0.85,
          width: max(16, targetSize.width - pad * 2),
          height: textH + 2
        )
        (footerText as NSString).draw(in: footerRect, withAttributes: footerAttrs)
      }

      UIColor.white.withAlphaComponent(0.14).setStroke()
      clipPath.lineWidth = 1.0
      clipPath.stroke()
    }
  }

  static func makeBadgeImage(
    symbolName: String,
    size: CGSize = CGSize(width: 90, height: 90),
    scale: CGFloat = 2.0,
    accentIndex: Int = 0
  ) -> UIImage {
    let pair = palettes[abs(accentIndex) % palettes.count]
    let format = UIGraphicsImageRendererFormat()
    format.scale = max(1.0, scale)
    format.opaque = false
    let renderer = UIGraphicsImageRenderer(size: size, format: format)
    return renderer.image { ctx in
      let rect = CGRect(origin: .zero, size: size)
      let path = UIBezierPath(roundedRect: rect, cornerRadius: min(size.width, size.height) * 0.22)
      path.addClip()
      if let gradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [pair.0.cgColor, pair.1.cgColor] as CFArray,
        locations: [0.0, 1.0]
      ) {
        ctx.cgContext.drawLinearGradient(
          gradient,
          start: CGPoint.zero,
          end: CGPoint(x: size.width, y: size.height),
          options: []
        )
      } else {
        pair.0.setFill()
        ctx.fill(rect)
      }
      let pointSize = min(size.width, size.height) * 0.42
      let config = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
      let baseSymbol = UIImage(systemName: symbolName, withConfiguration: config)
        ?? UIImage(systemName: "play.rectangle.fill", withConfiguration: config)
      if let symbol = baseSymbol?.withTintColor(.white, renderingMode: .alwaysOriginal) {
        let imgSize = symbol.size
        let origin = CGPoint(
          x: (size.width - imgSize.width) * 0.5,
          y: (size.height - imgSize.height) * 0.5
        )
        symbol.draw(in: CGRect(origin: origin, size: imgSize))
      }
    }
  }
}

final class CarPlayLocalProxyResourceLoader: NSObject, AVAssetResourceLoaderDelegate, URLSessionDataDelegate {
  private let targetURL: URL
  private let headers: [String: String]
  private let queue = DispatchQueue(label: "com.never88gone.redlook.carplay.resourceloader")
  private var session: URLSession!
  private var tasksById: [Int: AVAssetResourceLoadingRequest] = [:]
  private var tasksByRequest: [ObjectIdentifier: URLSessionDataTask] = [:]

  init(targetURL: URL, headers: [String: String]) {
    self.targetURL = targetURL
    self.headers = headers
    super.init()
    let config = URLSessionConfiguration.default
    config.requestCachePolicy = .reloadIgnoringLocalCacheData
    config.urlCache = nil
    let opQueue = OperationQueue()
    opQueue.underlyingQueue = queue
    opQueue.maxConcurrentOperationCount = 4
    self.session = URLSession(configuration: config, delegate: self, delegateQueue: opQueue)
  }

  var dispatchQueue: DispatchQueue { queue }

  func makeCustomAssetURL() -> URL? {
    guard var comps = URLComponents(url: targetURL, resolvingAgainstBaseURL: false) else {
      return nil
    }
    comps.scheme = "thlcarplay"
    return comps.url
  }

  func invalidate() {
    queue.async { [weak self] in
      guard let self else { return }
      self.tasksById.removeAll()
      self.tasksByRequest.removeAll()
      self.session.invalidateAndCancel()
    }
  }

  func resourceLoader(
    _ resourceLoader: AVAssetResourceLoader,
    shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
  ) -> Bool {
    var req = URLRequest(url: targetURL)
    for (k, v) in headers {
      req.setValue(v, forHTTPHeaderField: k)
    }
    if let dataReq = loadingRequest.dataRequest {
      let start = max(0, dataReq.requestedOffset)
      if dataReq.requestsAllDataToEndOfResource {
        if start > 0 {
          req.setValue("bytes=\(start)-", forHTTPHeaderField: "Range")
        }
      } else if dataReq.requestedLength > 0 {
        let end = start + Int64(dataReq.requestedLength) - 1
        req.setValue("bytes=\(start)-\(end)", forHTTPHeaderField: "Range")
      }
    }
    let task = session.dataTask(with: req)
    tasksById[task.taskIdentifier] = loadingRequest
    tasksByRequest[ObjectIdentifier(loadingRequest)] = task
    task.resume()
    return true
  }

  func resourceLoader(
    _ resourceLoader: AVAssetResourceLoader,
    didCancel loadingRequest: AVAssetResourceLoadingRequest
  ) {
    let key = ObjectIdentifier(loadingRequest)
    if let task = tasksByRequest.removeValue(forKey: key) {
      tasksById.removeValue(forKey: task.taskIdentifier)
      task.cancel()
    }
  }

  func urlSession(
    _ session: URLSession,
    dataTask: URLSessionDataTask,
    didReceive response: URLResponse,
    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
  ) {
    if let loadingReq = tasksById[dataTask.taskIdentifier],
       let infoReq = loadingReq.contentInformationRequest {
      infoReq.contentType = AVFileType.mp4.rawValue
      infoReq.isByteRangeAccessSupported = true
      var totalLen: Int64 = response.expectedContentLength
      if let http = response as? HTTPURLResponse {
        if let contentRange = http.value(forHTTPHeaderField: "Content-Range") ?? http.value(forHTTPHeaderField: "content-range"),
           let slashIdx = contentRange.lastIndex(of: "/") {
          let totalStr = contentRange[contentRange.index(after: slashIdx)...].trimmingCharacters(in: .whitespaces)
          if let parsed = Int64(totalStr), parsed > 0 {
            totalLen = parsed
          }
        } else if totalLen <= 0,
                  let clStr = http.value(forHTTPHeaderField: "Content-Length") ?? http.value(forHTTPHeaderField: "content-length"),
                  let parsed = Int64(clStr), parsed > 0 {
          totalLen = parsed
        }
      }
      if totalLen > 0 {
        infoReq.contentLength = totalLen
      }
      if #available(iOS 16.0, *) {
        infoReq.isEntireLengthAvailableOnDemand = true
      }
    }
    completionHandler(.allow)
  }

  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    guard let loadingReq = tasksById[dataTask.taskIdentifier], !loadingReq.isCancelled else {
      return
    }
    loadingReq.dataRequest?.respond(with: data)
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    guard let loadingReq = tasksById.removeValue(forKey: task.taskIdentifier) else {
      return
    }
    tasksByRequest.removeValue(forKey: ObjectIdentifier(loadingReq))
    guard !loadingReq.isCancelled else { return }
    if let error {
      if (error as NSError).code != NSURLErrorCancelled {
        loadingReq.finishLoading(with: error)
      }
    } else {
      loadingReq.finishLoading()
    }
  }
}

@MainActor
final class CarPlayCoordinator: NSObject, CPNowPlayingTemplateObserver, CPSearchTemplateDelegate, CPInterfaceControllerDelegate {
  static let shared = CarPlayCoordinator()

  var onRequestSessionConfigurationRefresh: (() -> Void)?

  private var channel: FlutterMethodChannel?
  private weak var scene: CPTemplateApplicationScene?
  private var interfaceController: CPInterfaceController?
  private var sessionConfiguration: CPSessionConfiguration?

  private var rootTabBar: CPTabBarTemplate?
  private var historyTemplate: CPListTemplate?
  private var recommendTemplate: CPListTemplate?
  private var libraryTemplate: CPListTemplate?
  private weak var activeEpisodeListTemplate: CPListTemplate?
  private var activeDetailDrama: CarPlayDramaItem?
  private var activeDetailEpisodes: [CarPlayEpisodeItem] = []
  private var activeDetailPayload: CarPlayDramaDetailPayload?
  private var activeDetailOfflineOnly: Bool = false

  private var dashboard = CarPlayDashboardPayload()
  private var isFetchingDashboard = false
  private var pendingRefreshAfterBind = false
  private var dashboardRetryTask: Task<Void, Never>?
  private var dashboardRetryCount = 0
  private var dashboardFetchGeneration = 0
  private var dashboardFetchTimeoutTask: Task<Void, Never>?
  private var recommendPage: Int = 1
  private var recommendCategory: String = ""
  private var isLoadingRecommendPage = false
  private var recommendPageTicket: UInt64 = 0

  private var player: AVPlayer?
  private var nowPlayingSessionStorage: AnyObject?
  private var activeResourceLoader: CarPlayLocalProxyResourceLoader?
  private var hostPlayerViewController: AVPlayerViewController?
  private let videoHostLayer = AVPlayerLayer()
  private var videoHostContainerView: UIView?
  private var externalPlaybackObservation: NSKeyValueObservation?
  private var fallbackNowPlayingTask: Task<Void, Never>?
  private var timeObserverToken: Any?
  private var timeControlObservation: NSKeyValueObservation?
  private var itemStatusObservation: NSKeyValueObservation?
  private var itemEndObserver: NSObjectProtocol?
  private var audioInterruptionObserver: NSObjectProtocol?
  private var appBecomeActiveObserver: NSObjectProtocol?

  private var currentDrama: CarPlayDramaItem?
  private var currentEpisodeNumber: Int = 0
  private var currentEpisodeTitle: String = ""
  private var currentEpisodes: [CarPlayEpisodeItem] = []
  private var currentAutoAdvance: Bool = true
  private var currentPlaybackRate: Float = 1.0
  private var preferOfflineForCurrentDrama: Bool = false
  private var playbackTicket: UInt64 = 0
  private var lastProgressReportTime: TimeInterval = 0
  private var nowPlayingArtwork: MPMediaItemArtwork?

  private var remoteCommandTokens: [(MPRemoteCommand, Any)] = []
  private var registeredCommandCenterId: ObjectIdentifier?
  private var nowPlayingObserverAdded = false
  private var latestSearchItems: [CarPlayDramaItem] = []
  private var searchGeneration: UInt64 = 0

  private let availableRates: [Float] = [1.0, 1.25, 1.5, 2.0, 0.75]

  var isConnected: Bool {
    interfaceController != nil
  }

  var isActivelyPlayingOrLoaded: Bool {
    player?.currentItem != nil && currentDrama != nil
  }

  var supportsVideoPlayback: Bool {
    if #available(iOS 26.4, *) {
      return sessionConfiguration?.supportsVideoPlayback ?? false
    }
    return false
  }

  private var carDisplayScale: CGFloat {
    let scale = interfaceController?.carTraitCollection.displayScale ?? 2.0
    return scale > 0 ? scale : 2.0
  }

  func bind(channel: FlutterMethodChannel) {
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      Task { @MainActor in
        self?.handleFlutterCall(call, result: result)
      }
    }
    resetDashboardFetchState()
    if isConnected || pendingRefreshAfterBind {
      pendingRefreshAfterBind = false
      refreshDashboard()
    }
  }

  private func resetDashboardFetchState() {
    dashboardFetchGeneration += 1
    isFetchingDashboard = false
    dashboardFetchTimeoutTask?.cancel()
    dashboardFetchTimeoutTask = nil
    dashboardRetryTask?.cancel()
    dashboardRetryTask = nil
    dashboardRetryCount = 0
    isLoadingRecommendPage = false
    recommendPageTicket &+= 1
  }

  private func buildDiagnosticsState() -> [String: Any] {
    var carPlayVideoOs = false
    if #available(iOS 26.4, *) {
      carPlayVideoOs = true
    }
    let topType: String = interfaceController?.topTemplate.map { String(describing: type(of: $0)) } ?? ""
    let tabTitles: [String] = [
      historyTemplate?.tabTitle,
      recommendTemplate?.tabTitle,
      libraryTemplate?.tabTitle,
    ].compactMap { $0 }
    let recIsCard: Bool = recommendTemplate?.sections.first?.items.first is CPListImageRowItem
    let histIsCard: Bool = dashboard.history.isEmpty
      ? true
      : (historyTemplate?.sections.first?.items.first is CPListImageRowItem)
    let currentItem = player?.currentItem
    let presSize: CGSize = currentItem?.presentationSize ?? .zero
    let hasTrack: Bool = (currentItem?.tracks.contains(where: { $0.assetTrack?.mediaType == .video }) ?? false)
      || (presSize.width.isFinite && presSize.width > 0 && presSize.height.isFinite && presSize.height > 0)
    let rawPos: Double = player?.currentTime().seconds ?? 0
    let rawDur: Double = currentItem?.duration.seconds ?? 0
    let posSec: Double = (rawPos.isFinite && rawPos >= 0) ? rawPos : 0
    let durSec: Double = (rawDur.isFinite && rawDur > 0) ? rawDur : 0
    let videoWidth: Double = presSize.width.isFinite ? Double(presSize.width) : 0
    let videoHeight: Double = presSize.height.isFinite ? Double(presSize.height) : 0

    var payload: [String: Any] = [:]
    payload["connected"] = isConnected
    payload["osVersion"] = UIDevice.current.systemVersion
    payload["carPlayVideoOsSupported"] = carPlayVideoOs
    payload["supportsVideoPlayback"] = supportsVideoPlayback
    payload["dashboardReady"] = dashboard.ready
    payload["locked"] = dashboard.locked
    payload["tabCount"] = rootTabBar?.templates.count ?? 0
    payload["tabTitles"] = tabTitles
    payload["recommendUsingCardRow"] = recIsCard
    payload["historyUsingCardRow"] = histIsCard
    payload["recommendCount"] = dashboard.recommendations.count
    payload["recommendPage"] = dashboard.recommendPage
    payload["recommendHasMore"] = dashboard.recommendHasMore
    payload["recommendCategory"] = dashboard.recommendCategory
    payload["categoryCount"] = dashboard.categories.count
    payload["historyCount"] = dashboard.history.count
    payload["favoritesCount"] = dashboard.favorites.count
    payload["offlineCount"] = dashboard.offlineDramas.count
    payload["topTemplateType"] = topType
    payload["templateStackDepth"] = interfaceController?.templates.count ?? 0
    payload["activeDetailDramaId"] = activeDetailDrama?.id ?? ""
    payload["activeDetailDramaTitle"] = activeDetailDrama?.title ?? ""
    payload["activeDetailEpisodeCount"] = activeDetailEpisodes.count
    payload["playing"] = player?.timeControlStatus == .playing
    payload["timeControlStatus"] = player?.timeControlStatus.rawValue ?? -1
    payload["playerItemStatus"] = currentItem?.status.rawValue ?? -1
    payload["externalPlaybackActive"] = player?.isExternalPlaybackActive ?? false
    if #available(iOS 16.0, *), let session = nowPlayingSessionStorage as? MPNowPlayingSession {
      payload["nowPlayingSessionActive"] = session.isActive
      payload["nowPlayingSessionCanBecomeActive"] = session.canBecomeActive
    } else {
      payload["nowPlayingSessionActive"] = false
      payload["nowPlayingSessionCanBecomeActive"] = false
    }
    payload["videoHostAttachedToWindow"] = (hostPlayerViewController?.view.window != nil) || (videoHostContainerView?.window != nil)
    payload["videoHostReadyForDisplay"] = (hostPlayerViewController?.isReadyForDisplay ?? false) || videoHostLayer.isReadyForDisplay
    payload["hasVideoTrack"] = hasTrack
    payload["videoNaturalWidth"] = videoWidth
    payload["videoNaturalHeight"] = videoHeight
    payload["currentDramaId"] = currentDrama?.id ?? ""
    payload["currentDramaTitle"] = currentDrama?.title ?? ""
    payload["currentEpisodeNumber"] = currentEpisodeNumber
    payload["currentPosition"] = posSec
    payload["currentDuration"] = durSec
    return payload
  }

  private func handleFlutterCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "notifyLibraryChanged":
      if isConnected {
        refreshDashboard()
      }
      result(true)
    case "getConnectionState":
      result([
        "connected": isConnected,
        "supportsVideoPlayback": supportsVideoPlayback,
        "playing": player?.timeControlStatus == .playing,
        "dramaId": currentDrama?.id as Any,
        "episodeNumber": currentEpisodeNumber,
      ])
    case "stopCarPlayPlayback":
      stopPlayback(reportFinalProgress: true)
      result(true)
    case "setSyntheticCoversOnly":
      let args = call.arguments as? [String: Any]
      let enabled = (args?["enabled"] as? Bool) ?? false
      CarPlayCoverLoader.shared.syntheticOnlyMode = enabled
      if isConnected && dashboard.ready {
        applyDashboardToTemplates()
      }
      result(true)
    case "getDiagnosticsState":
      result(buildDiagnosticsState())
    case "automationOpenRecommendation":
      let args = call.arguments as? [String: Any]
      let index = (args?["index"] as? NSNumber)?.intValue ?? 0
      guard isConnected, index >= 0, index < dashboard.recommendations.count else {
        result(false)
        return
      }
      let targetDrama = dashboard.recommendations[index]
      openDramaDetail(drama: targetDrama, offlineOnly: false) {
        result(true)
      }
    case "automationPlayEpisode":
      let args = call.arguments as? [String: Any]
      let epNum = max(1, (args?["episodeNumber"] as? NSNumber)?.intValue ?? 1)
      let targetDrama = activeDetailDrama ?? dashboard.recommendations.first ?? dashboard.history.first?.drama
      guard isConnected, let drama = targetDrama else {
        result(false)
        return
      }
      startPlayback(drama: drama, episodeNumber: epNum, preferOffline: false) {
        result(true)
      }
    case "automationPopToRoot":
      guard let controller = interfaceController else {
        result(false)
        return
      }
      if controller.templates.count > 1 {
        controller.popToRootTemplate(animated: true) { _, _ in
          result(true)
        }
      } else {
        result(true)
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  func connect(
    scene: CPTemplateApplicationScene,
    interfaceController: CPInterfaceController,
    sessionConfiguration: CPSessionConfiguration
  ) {
    self.scene = scene
    self.interfaceController = interfaceController
    self.interfaceController?.delegate = self
    self.sessionConfiguration = sessionConfiguration

    observeAppBecomingActiveIfNeeded()
    configureNowPlayingTemplate()
    setupRootTemplates(on: interfaceController)

    resetDashboardFetchState()
    if channel != nil {
      refreshDashboard()
    } else {
      pendingRefreshAfterBind = true
      (UIApplication.shared.delegate as? AppDelegate)?.ensureEngineReadyForCarPlay()
      scheduleDashboardRetry()
    }
  }

  func disconnect(interfaceController: CPInterfaceController) {
    guard self.interfaceController === interfaceController || self.interfaceController == nil else {
      return
    }
    resetDashboardFetchState()
    reportCurrentProgress(force: true)
    if nowPlayingObserverAdded {
      CPNowPlayingTemplate.shared.remove(self)
      nowPlayingObserverAdded = false
    }
    if let obs = appBecomeActiveObserver {
      NotificationCenter.default.removeObserver(obs)
      appBecomeActiveObserver = nil
    }
    self.interfaceController?.delegate = nil
    self.scene = nil
    self.interfaceController = nil
    self.sessionConfiguration = nil
    self.rootTabBar = nil
    self.historyTemplate = nil
    self.recommendTemplate = nil
    self.libraryTemplate = nil
    self.activeEpisodeListTemplate = nil
    self.activeDetailDrama = nil
    self.activeDetailEpisodes = []
    self.activeDetailPayload = nil
    self.activeDetailOfflineOnly = false
    if player == nil {
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
  }

  func handleSessionConfigurationChanged(_ configuration: CPSessionConfiguration) {
    let previousSupportsVideo = supportsVideoPlayback
    self.sessionConfiguration = configuration
    guard isConnected else { return }
    applyDashboardToTemplates()
    refreshActiveDetailTemplateIfNeeded()
    if !previousSupportsVideo && supportsVideoPlayback,
       let controller = interfaceController,
       controller.topTemplate === CPNowPlayingTemplate.shared {
      controller.popTemplate(animated: true) { _, _ in }
    }
  }

  private func configureNowPlayingTemplate() {
    let nowPlaying = CPNowPlayingTemplate.shared
    nowPlaying.isUpNextButtonEnabled = true
    nowPlaying.upNextTitle = "选集"
    nowPlaying.isAlbumArtistButtonEnabled = true
    if #available(iOS 27.0, *) {
      nowPlaying.allowsMiniPlayer = true
    }
    if !nowPlayingObserverAdded {
      nowPlaying.add(self)
      nowPlayingObserverAdded = true
    }
    let rateButton = CPNowPlayingPlaybackRateButton { [weak self] _ in
      Task { @MainActor in
        self?.cyclePlaybackRate()
      }
    }
    nowPlaying.updateNowPlayingButtons([rateButton])
  }

  private func setupRootTemplates(on controller: CPInterfaceController) {
    let history = CPListTemplate(
      title: "继续观看",
      sections: [makeSingleItemSection(title: "正在加载短剧资料…", subtitle: "请稍候")]
    )
    history.tabTitle = "继续观看"
    history.tabImage = UIImage(systemName: "play.tv.fill") ?? UIImage(systemName: "play.rectangle.fill")
    if #available(iOS 18.4, *) {
      history.showsSpinnerWhileEmpty = false
    }

    let recommend = CPListTemplate(
      title: "推荐短剧",
      sections: [makeSingleItemSection(title: "正在加载推荐短剧…", subtitle: "请稍候")]
    )
    recommend.tabTitle = "推荐"
    recommend.tabImage = UIImage(systemName: "sparkles.tv.fill") ?? UIImage(systemName: "tv.fill")
    recommend.trailingNavigationBarButtons = makeBrowseBarButtons()
    if #available(iOS 18.4, *) {
      recommend.showsSpinnerWhileEmpty = false
    }

    let library = CPListTemplate(
      title: "收藏与离线",
      sections: [makeSingleItemSection(title: "正在加载本地片库…", subtitle: "请稍候")]
    )
    library.tabTitle = "片库"
    library.tabImage = UIImage(systemName: "arrow.down.circle.fill") ?? UIImage(systemName: "folder.fill")
    library.trailingNavigationBarButtons = [makeRefreshBarButton()]
    if #available(iOS 18.4, *) {
      library.showsSpinnerWhileEmpty = false
    }

    self.historyTemplate = history
    self.recommendTemplate = recommend
    self.libraryTemplate = library

    let maxTabs = max(1, CPTabBarTemplate.maximumTabCount)
    let tabs = Array([history, recommend, library].prefix(maxTabs))
    let tabBar = CPTabBarTemplate(templates: tabs)
    self.rootTabBar = tabBar
    controller.setRootTemplate(tabBar, animated: false) { _, _ in }
  }

  private func makeBrowseBarButtons() -> [CPBarButton] {
    var buttons: [CPBarButton] = []
    if let searchIcon = UIImage(systemName: "magnifyingglass") {
      let searchBtn = CPBarButton(image: searchIcon) { [weak self] _ in
        Task { @MainActor in
          self?.openSearchTemplate()
        }
      }
      buttons.append(searchBtn)
    } else {
      let searchBtn = CPBarButton(title: "搜索") { [weak self] _ in
        Task { @MainActor in
          self?.openSearchTemplate()
        }
      }
      buttons.append(searchBtn)
    }
    buttons.append(makeRefreshBarButton())
    return Array(buttons.prefix(2))
  }

  private func makeRefreshBarButton() -> CPBarButton {
    if let icon = UIImage(systemName: "arrow.clockwise") {
      return CPBarButton(image: icon) { [weak self] _ in
        Task { @MainActor in
          self?.refreshDashboard(force: true)
        }
      }
    }
    return CPBarButton(title: "刷新") { [weak self] _ in
      Task { @MainActor in
        self?.refreshDashboard(force: true)
      }
    }
  }

  func refreshDashboard(force: Bool = false) {
    onRequestSessionConfigurationRefresh?()
    guard !isFetchingDashboard else { return }
    guard let channel else {
      pendingRefreshAfterBind = true
      (UIApplication.shared.delegate as? AppDelegate)?.ensureEngineReadyForCarPlay()
      scheduleDashboardRetry()
      return
    }
    isFetchingDashboard = true
    let generation = dashboardFetchGeneration
    let args: [String: Any] = [
      "page": recommendPage,
      "category": recommendCategory,
      "force": force,
    ]
    dashboardFetchTimeoutTask?.cancel()
    dashboardFetchTimeoutTask = Task { @MainActor [weak self] in
      try? await Task.sleep(nanoseconds: 8_000_000_000)
      guard !Task.isCancelled, let self, self.dashboardFetchGeneration == generation, self.isFetchingDashboard else { return }
      self.dashboardFetchGeneration += 1
      self.isFetchingDashboard = false
      self.dashboardFetchTimeoutTask = nil
      self.scheduleDashboardRetry()
    }
    channel.invokeMethod("getDashboard", arguments: args) { [weak self] response in
      Task { @MainActor in
        guard let self, self.dashboardFetchGeneration == generation else { return }
        self.isFetchingDashboard = false
        self.dashboardFetchTimeoutTask?.cancel()
        self.dashboardFetchTimeoutTask = nil
        if let dict = response as? [String: Any] {
          let payload = CarPlayDashboardPayload(dict: dict)
          self.dashboard = payload
          if payload.ready && !payload.locked {
            self.recommendPage = payload.recommendPage
            self.recommendCategory = payload.recommendCategory
          }
          self.applyDashboardToTemplates()
          if !self.dashboard.ready && !self.dashboard.locked {
            self.scheduleDashboardRetry()
          } else {
            self.dashboardRetryTask?.cancel()
            self.dashboardRetryTask = nil
            self.dashboardRetryCount = 0
          }
        } else if let err = response as? FlutterError {
          self.applyErrorToTemplates(message: err.message ?? "获取数据失败")
        } else {
          self.scheduleDashboardRetry()
        }
      }
    }
  }

  private func scheduleDashboardRetry() {
    guard isConnected else { return }
    dashboardRetryTask?.cancel()
    dashboardRetryCount += 1
    let delay: UInt64 = dashboardRetryCount <= 20 ? 700_000_000 : 3_000_000_000
    dashboardRetryTask = Task { @MainActor [weak self] in
      try? await Task.sleep(nanoseconds: delay)
      guard !Task.isCancelled, let self, self.isConnected else { return }
      self.refreshDashboard()
    }
  }

  private func applyErrorToTemplates(message: String) {
    historyTemplate?.updateSections([makeSingleItemSection(title: "暂无法读取数据", subtitle: message)])
    recommendTemplate?.updateSections([makeSingleItemSection(title: "暂无法读取数据", subtitle: message)])
    libraryTemplate?.updateSections([makeSingleItemSection(title: "暂无法读取数据", subtitle: message)])
  }

  private func applyDashboardToTemplates() {
    guard isConnected else { return }
    if dashboard.locked {
      let title = "应用隐私锁已开启"
      let subtitle = "请先在 iPhone 上解锁糖葫芦Haw 后再在 CarPlay 浏览"
      historyTemplate?.updateSections([makeSingleItemSection(title: title, subtitle: subtitle)])
      recommendTemplate?.updateSections([makeSingleItemSection(title: title, subtitle: subtitle)])
      libraryTemplate?.updateSections([makeSingleItemSection(title: title, subtitle: subtitle)])
      return
    }

    if !dashboard.ready {
      let title = "正在初始化数据源…"
      let subtitle = "首次连接正在加载本地片库"
      historyTemplate?.updateSections([makeSingleItemSection(title: title, subtitle: subtitle)])
      recommendTemplate?.updateSections([makeSingleItemSection(title: title, subtitle: subtitle)])
      libraryTemplate?.updateSections([makeSingleItemSection(title: title, subtitle: subtitle)])
      return
    }

    let maxItems = max(6, Int(CPListTemplate.maximumItemCount))
    let maxSections = max(1, Int(CPListTemplate.maximumSectionCount))
    let supportsMultiLineCards: Bool
    if #available(iOS 26.0, *) {
      supportsMultiLineCards = true
    } else {
      supportsMultiLineCards = false
    }
    let cardsPerRowItem = CarPlayCardGridLayout.maxElementsPerRowItem(
      supportsMultipleLines: supportsMultiLineCards
    )
    let videoBadge = supportsVideoPlayback ? "驻车视频模式" : "兼容车载播放"

    // 1. 继续观看（海报卡片网格 + 查看全部记录分页入口）
    if dashboard.history.isEmpty {
      let empty = makePlaceholderItem(title: "暂无观看记录", subtitle: "可在「推荐」或「片库」点选短剧卡片开始观看（\(videoBadge)）")
      historyTemplate?.updateSections([CPListSection(items: [empty])])
    } else {
      let allHistoryEntries = dashboard.history.enumerated().map { idx, entry -> CarPlayCardEntry in
        let isCurrent = currentDrama?.id == entry.drama.id && currentEpisodeNumber == entry.episode
        let badge = isCurrent && (player?.timeControlStatus == .playing)
          ? "播放中"
          : "第 \(entry.episode) 集"
        return CarPlayCardEntry(
          drama: entry.drama,
          title: entry.drama.title,
          subtitle: entry.progressText,
          badge: badge,
          accentIndex: idx,
          directVideoPlay: true,
          isCurrentPlaying: isCurrent,
          position: entry.position,
          duration: entry.duration
        ) { [weak self] completion in
          self?.startPlayback(
            drama: entry.drama,
            episodeNumber: entry.episode,
            preferOffline: false,
            completion: completion
          )
        }
      }
      let historyRowsBudget = CarPlayCardGridLayout.rowItemBudget(
        totalCount: allHistoryEntries.count,
        maxItemBudget: maxItems,
        elementsPerRowItem: cardsPerRowItem
      )
      let historyResult = makePosterCardSection(
        sectionHeader: "继续观看 · \(videoBadge)",
        entries: allHistoryEntries,
        maxRowsBudget: historyRowsBudget
      )
      var historySections: [CPListSection] = [historyResult.section]
      if historyResult.shownCount < allHistoryEntries.count && maxSections > 1 {
        let moreItem = makeActionItem(
          title: "查看全部观看记录（共 \(allHistoryEntries.count) 部）",
          subtitle: "当前卡片展示前 \(historyResult.shownCount) 部，点击继续浏览更多",
          symbolName: "list.bullet.rectangle.fill",
          accentIndex: 2
        ) { [weak self] completion in
          self?.openPaginatedDramaList(
            title: "全部观看记录",
            entries: allHistoryEntries.map {
              CarPlayPaginatedEntry(
                drama: $0.drama,
                subtitle: $0.subtitle,
                offlineOnly: false,
                onSelect: $0.onSelect
              )
            },
            completion: completion
          )
        }
        historySections.append(CPListSection(items: [moreItem], header: nil, sectionIndexTitle: nil))
      }
      historyTemplate?.updateSections(Array(historySections.prefix(maxSections)))
    }

    // 2. 推荐短剧（多行海报卡片网格 + 分页翻页 + 分类筛选）
    let activeCatName = activeRecommendCategoryName()
    let recHeader = "\(dashboard.sourceName) · \(activeCatName) · 第 \(dashboard.recommendPage) 页"
    var recActions: [CPListItem] = []
    if isLoadingRecommendPage {
      recActions.append(
        makePlaceholderItem(title: "正在加载第 \(recommendPage) 页…", subtitle: "请稍候")
      )
    } else {
      if dashboard.recommendHasMore {
        let nextPage = dashboard.recommendPage + 1
        recActions.append(
          makeActionItem(
            title: "换一批 · 下一页（第 \(nextPage) 页）",
            subtitle: "加载更多「\(activeCatName)」短剧",
            symbolName: "arrow.right.circle.fill",
            accentIndex: 0
          ) { [weak self] completion in
            self?.loadRecommendationsPage(page: nextPage, category: self?.recommendCategory ?? "", force: false, completion: completion)
          }
        )
      }
      if dashboard.recommendPage > 1 {
        let prevPage = dashboard.recommendPage - 1
        recActions.append(
          makeActionItem(
            title: "上一页（第 \(prevPage) 页）",
            subtitle: "返回查看前一批推荐剧集",
            symbolName: "arrow.left.circle.fill",
            accentIndex: 1
          ) { [weak self] completion in
            self?.loadRecommendationsPage(page: prevPage, category: self?.recommendCategory ?? "", force: false, completion: completion)
          }
        )
      }
      if dashboard.categories.count > 1 {
        recActions.append(
          makeActionItem(
            title: "切换分类 · \(activeCatName)",
            subtitle: "共有 \(dashboard.categories.count) 个分类频道可选",
            symbolName: "line.3.horizontal.decrease.circle.fill",
            accentIndex: 3
          ) { [weak self] completion in
            self?.openCategoryPickerTemplate(completion: completion)
          }
        )
      }
    }

    if dashboard.recommendations.isEmpty {
      var sections: [CPListSection] = [
        CPListSection(
          items: [
            makePlaceholderItem(
              title: isLoadingRecommendPage ? "正在加载推荐内容…" : "本页暂无推荐内容",
              subtitle: isLoadingRecommendPage ? "请稍候" : "可切换分类或点击右上角刷新重试"
            )
          ]
        )
      ]
      if !recActions.isEmpty && maxSections > 1 {
        sections.append(CPListSection(items: Array(recActions.prefix(max(1, maxItems - 1))), header: "分页与筛选", sectionIndexTitle: nil))
      }
      recommendTemplate?.updateSections(Array(sections.prefix(maxSections)))
    } else {
      let recEntries = dashboard.recommendations.enumerated().map { idx, drama -> CarPlayCardEntry in
        let isCurrent = (currentDrama?.id == drama.id) && (player?.timeControlStatus == .playing)
        let badge = isCurrent ? "播放中" : (drama.category.isEmpty ? "热播" : drama.category)
        return CarPlayCardEntry(
          drama: drama,
          title: drama.title,
          subtitle: drama.subtitleText,
          badge: badge,
          accentIndex: idx,
          directVideoPlay: false,
          isCurrentPlaying: isCurrent,
          position: 0,
          duration: 0
        ) { [weak self] completion in
          self?.openDramaDetail(drama: drama, offlineOnly: false, completion: completion)
        }
      }

      let recAvailableRows = max(1, maxItems - recActions.count)
      let recCardBudget = CarPlayCardGridLayout.rowItemBudget(
        totalCount: recEntries.count,
        maxItemBudget: recAvailableRows,
        elementsPerRowItem: cardsPerRowItem
      )
      let recResult = makePosterCardSection(
        sectionHeader: recHeader,
        entries: recEntries,
        maxRowsBudget: recCardBudget
      )

      if recResult.shownCount < recEntries.count {
        let remainingCount = recEntries.count - recResult.shownCount
        recActions.append(
          makeActionItem(
            title: "本页更多清单（还有 \(remainingCount) 部）",
            subtitle: "本页共 \(recEntries.count) 部短剧，点击列表分页查看",
            symbolName: "square.grid.2x2.fill",
            accentIndex: 4
          ) { [weak self] completion in
            self?.openPaginatedDramaList(
              title: "第 \(self?.dashboard.recommendPage ?? 1) 页全部短剧",
              entries: recEntries.map {
                CarPlayPaginatedEntry(
                  drama: $0.drama,
                  subtitle: $0.subtitle,
                  offlineOnly: false,
                  onSelect: $0.onSelect
                )
              },
              completion: completion
            )
          }
        )
      }

      var recSections: [CPListSection] = [recResult.section]
      let remainingItemBudget = max(0, maxItems - recResult.section.items.count)
      if !recActions.isEmpty && remainingItemBudget > 0 && maxSections > 1 {
        recSections.append(
          CPListSection(
            items: Array(recActions.prefix(remainingItemBudget)),
            header: "翻页与筛选",
            sectionIndexTitle: nil
          )
        )
      }
      recommendTemplate?.updateSections(Array(recSections.prefix(maxSections)))
    }

    // 3. 收藏与离线（双卡片分区 + 查看全部入口）
    var librarySections: [CPListSection] = []
    var remainingItems = maxItems
    if !dashboard.offlineDramas.isEmpty && remainingItems > 0 {
      let offlineEntries = dashboard.offlineDramas.enumerated().map { idx, off -> CarPlayCardEntry in
        CarPlayCardEntry(
          drama: off.drama,
          title: off.drama.title,
          subtitle: "已缓存 \(off.downloadedCount) 集 · 免流视频",
          badge: "离线 \(off.downloadedCount) 集",
          accentIndex: idx + 3,
          directVideoPlay: false,
          isCurrentPlaying: (currentDrama?.id == off.drama.id) && (player?.timeControlStatus == .playing),
          position: 0,
          duration: 0
        ) { [weak self] completion in
          self?.openDramaDetail(drama: off.drama, offlineOnly: true, completion: completion)
        }
      }
      let reserveForFav = dashboard.favorites.isEmpty ? 0 : 2
      let maxOfflineBudget = max(1, remainingItems - reserveForFav)
      let offlineRowBudget = CarPlayCardGridLayout.rowItemBudget(
        totalCount: offlineEntries.count,
        maxItemBudget: maxOfflineBudget,
        elementsPerRowItem: cardsPerRowItem
      )
      let offlineResult = makePosterCardSection(
        sectionHeader: "已下载离线视频",
        entries: offlineEntries,
        maxRowsBudget: offlineRowBudget
      )
      var offlineItems: [CPListTemplateItem] = offlineResult.section.items
      if offlineResult.shownCount < offlineEntries.count && (remainingItems - offlineItems.count - reserveForFav) > 0 {
        let moreOffline = makeActionItem(
          title: "查看全部离线视频（共 \(offlineEntries.count) 部）",
          subtitle: "卡片已展示前 \(offlineResult.shownCount) 部",
          symbolName: "arrow.down.circle.fill",
          accentIndex: 5
        ) { [weak self] completion in
          self?.openPaginatedDramaList(
            title: "全部离线视频",
            entries: offlineEntries.map {
              CarPlayPaginatedEntry(
                drama: $0.drama,
                subtitle: $0.subtitle,
                offlineOnly: true,
                onSelect: $0.onSelect
              )
            },
            completion: completion
          )
        }
        offlineItems.append(moreOffline)
      }
      remainingItems -= offlineItems.count
      librarySections.append(CPListSection(items: offlineItems, header: nil, sectionIndexTitle: nil))
    }

    if !dashboard.favorites.isEmpty && remainingItems > 0 && librarySections.count < maxSections {
      let favEntries = dashboard.favorites.enumerated().map { idx, drama -> CarPlayCardEntry in
        CarPlayCardEntry(
          drama: drama,
          title: drama.title,
          subtitle: drama.subtitleText,
          badge: drama.category.isEmpty ? "收藏" : drama.category,
          accentIndex: idx + 1,
          directVideoPlay: false,
          isCurrentPlaying: (currentDrama?.id == drama.id) && (player?.timeControlStatus == .playing),
          position: 0,
          duration: 0
        ) { [weak self] completion in
          self?.openDramaDetail(drama: drama, offlineOnly: false, completion: completion)
        }
      }
      let favRowBudget = CarPlayCardGridLayout.rowItemBudget(
        totalCount: favEntries.count,
        maxItemBudget: remainingItems,
        elementsPerRowItem: cardsPerRowItem
      )
      let favResult = makePosterCardSection(
        sectionHeader: "我的收藏",
        entries: favEntries,
        maxRowsBudget: favRowBudget
      )
      var favItems: [CPListTemplateItem] = favResult.section.items
      if favResult.shownCount < favEntries.count && (remainingItems - favItems.count) > 0 {
        let moreFav = makeActionItem(
          title: "查看全部收藏（共 \(favEntries.count) 部）",
          subtitle: "卡片已展示前 \(favResult.shownCount) 部",
          symbolName: "heart.fill",
          accentIndex: 1
        ) { [weak self] completion in
          self?.openPaginatedDramaList(
            title: "全部收藏剧集",
            entries: favEntries.map {
              CarPlayPaginatedEntry(
                drama: $0.drama,
                subtitle: $0.subtitle,
                offlineOnly: false,
                onSelect: $0.onSelect
              )
            },
            completion: completion
          )
        }
        favItems.append(moreFav)
      }
      librarySections.append(CPListSection(items: favItems, header: nil, sectionIndexTitle: nil))
    }

    if librarySections.isEmpty {
      librarySections.append(CPListSection(items: [
        makePlaceholderItem(title: "暂无离线或收藏剧集", subtitle: "在手机端收藏或下载的短剧会自动以海报卡片同步到此处")
      ]))
    }
    libraryTemplate?.updateSections(Array(librarySections.prefix(maxSections)))
  }

  private struct CarPlayPosterSectionResult {
    let section: CPListSection
    let shownCount: Int
  }

  private struct CarPlayPaginatedEntry {
    let drama: CarPlayDramaItem
    let subtitle: String
    let offlineOnly: Bool
    let onSelect: (@escaping () -> Void) -> Void
  }

  private func activeRecommendCategoryName() -> String {
    if let matched = dashboard.categories.first(where: { $0.id == dashboard.recommendCategory }) {
      return matched.name
    }
    return dashboard.recommendCategory.isEmpty ? "全部" : dashboard.recommendCategory
  }

  private func loadRecommendationsPage(
    page: Int,
    category: String,
    force: Bool,
    completion: @escaping () -> Void
  ) {
    let safePage = max(1, page)
    let cleanCategory = category.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let channel else {
      completion()
      return
    }
    recommendPage = safePage
    recommendCategory = cleanCategory
    isLoadingRecommendPage = true
    recommendPageTicket &+= 1
    let ticket = recommendPageTicket
    applyDashboardToTemplates()
    completion()

    let args: [String: Any] = [
      "page": safePage,
      "category": cleanCategory,
      "force": force,
    ]
    channel.invokeMethod("loadRecommendationsPage", arguments: args) { [weak self] response in
      Task { @MainActor in
        guard let self, self.recommendPageTicket == ticket else { return }
        self.isLoadingRecommendPage = false
        if let dict = response as? [String: Any] {
          let items = (dict["items"] as? [[String: Any]] ?? []).compactMap(CarPlayDramaItem.init)
          let loadedPage = max(1, (dict["page"] as? NSNumber)?.intValue ?? safePage)
          let hasMore = (dict["hasMore"] as? Bool) ?? false
          let loadedCat = (dict["category"] as? String ?? cleanCategory).trimmingCharacters(in: .whitespacesAndNewlines)
          let cats = (dict["categories"] as? [[String: Any]] ?? []).compactMap(CarPlayCategoryItem.init)

          self.dashboard.recommendations = items
          self.dashboard.recommendPage = loadedPage
          self.dashboard.recommendHasMore = hasMore
          self.dashboard.recommendCategory = loadedCat
          if !cats.isEmpty {
            self.dashboard.categories = cats
          }
          self.recommendPage = loadedPage
          self.recommendCategory = loadedCat
          self.applyDashboardToTemplates()
        } else if let err = response as? FlutterError {
          self.applyDashboardToTemplates()
          self.presentAlert(title: "翻页失败", message: err.message ?? "请稍后重试")
        } else {
          self.applyDashboardToTemplates()
        }
      }
    }
  }

  private func openCategoryPickerTemplate(completion: @escaping () -> Void) {
    guard let controller = interfaceController else {
      completion()
      return
    }
    let categories = dashboard.categories.isEmpty
      ? [CarPlayCategoryItem(dict: ["id": "", "name": "全部"])].compactMap { $0 }
      : dashboard.categories
    let maxItems = max(6, Int(CPListTemplate.maximumItemCount))
    let items: [CPListItem] = categories.prefix(maxItems).enumerated().map { idx, cat in
      let isSelected = cat.id == recommendCategory
      let badge = CarPlayArtworkFactory.makeBadgeImage(
        symbolName: isSelected ? "checkmark.circle.fill" : "tag.fill",
        size: CPListItem.maximumImageSize,
        scale: carDisplayScale,
        accentIndex: idx
      )
      let item = CPListItem(
        text: cat.name,
        detailText: isSelected ? "当前选中频道" : "点击切换到此频道",
        image: badge,
        accessoryImage: nil,
        accessoryType: isSelected ? .none : .disclosureIndicator
      )
      item.handler = { [weak self] _, itemCompletion in
        Task { @MainActor in
          guard let self else {
            itemCompletion()
            return
          }
          controller.popTemplate(animated: true) { _, _ in }
          self.loadRecommendationsPage(page: 1, category: cat.id, force: true, completion: itemCompletion)
        }
      }
      return item
    }
    let picker = CPListTemplate(title: "选择推荐分类", sections: [CPListSection(items: items)])
    if #available(iOS 18.4, *) {
      picker.showsSpinnerWhileEmpty = false
    }
    controller.pushTemplate(picker, animated: true) { _, _ in
      completion()
    }
  }

  private func openPaginatedDramaList(
    title: String,
    entries: [CarPlayPaginatedEntry],
    startIndex: Int = 0,
    completion: @escaping () -> Void
  ) {
    guard let controller = interfaceController, startIndex < entries.count else {
      completion()
      return
    }
    let maxItems = max(6, Int(CPListTemplate.maximumItemCount))
    let remaining = entries.count - startIndex
    let hasMoreSlice = remaining > maxItems
    let sliceLimit = hasMoreSlice ? max(1, maxItems - 1) : remaining
    let endIndex = min(startIndex + sliceLimit, entries.count)

    var items: [CPListItem] = (startIndex..<endIndex).map { idx in
      let entry = entries[idx]
      let badge = CarPlayArtworkFactory.makeBadgeImage(
        symbolName: entry.offlineOnly ? "arrow.down.circle.fill" : "film.stack.fill",
        size: CPListItem.maximumImageSize,
        scale: carDisplayScale,
        accentIndex: idx
      )
      let item = CPListItem(
        text: entry.drama.title,
        detailText: entry.subtitle,
        image: badge,
        accessoryImage: nil,
        accessoryType: .disclosureIndicator
      )
      item.isPlaying = (currentDrama?.id == entry.drama.id) && (player?.timeControlStatus == .playing)
      item.handler = { _, itemCompletion in
        Task { @MainActor in
          entry.onSelect(itemCompletion)
        }
      }
      return item
    }

    if hasMoreSlice {
      let leftCount = entries.count - endIndex
      items.append(
        makeActionItem(
          title: "下一页（还有 \(leftCount) 部）",
          subtitle: "点击浏览第 \(endIndex + 1)–\(min(endIndex + sliceLimit, entries.count)) 部",
          symbolName: "chevron.right.circle.fill",
          accentIndex: 0
        ) { [weak self] nextCompletion in
          self?.openPaginatedDramaList(
            title: title,
            entries: entries,
            startIndex: endIndex,
            completion: nextCompletion
          )
        }
      )
    }

    let pageLabel = startIndex == 0 ? title : "\(title)（第 \(startIndex + 1)–\(endIndex) 部）"
    let listTemplate = CPListTemplate(title: pageLabel, sections: [CPListSection(items: items)])
    if #available(iOS 18.4, *) {
      listTemplate.showsSpinnerWhileEmpty = false
    }
    controller.pushTemplate(listTemplate, animated: true) { _, _ in
      completion()
    }
  }

  private func makeActionItem(
    title: String,
    subtitle: String,
    symbolName: String,
    accentIndex: Int,
    onSelect: @escaping (@escaping () -> Void) -> Void
  ) -> CPListItem {
    let icon = CarPlayArtworkFactory.makeBadgeImage(
      symbolName: symbolName,
      size: CPListItem.maximumImageSize,
      scale: carDisplayScale,
      accentIndex: accentIndex
    )
    let item = CPListItem(
      text: title,
      detailText: subtitle,
      image: icon,
      accessoryImage: nil,
      accessoryType: .disclosureIndicator
    )
    item.handler = { _, completion in
      Task { @MainActor in
        onSelect(completion)
      }
    }
    return item
  }

  private struct CarPlayCardEntry {
    let drama: CarPlayDramaItem
    let title: String
    let subtitle: String
    let badge: String
    let accentIndex: Int
    let directVideoPlay: Bool
    let isCurrentPlaying: Bool
    let position: Double
    let duration: Double
    let onSelect: (@escaping () -> Void) -> Void
  }

  func handleCoverArtworkLoaded(for coverKey: String, image: UIImage) {
    if let current = currentDrama, current.cover == coverKey {
      nowPlayingArtwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
      updateNowPlayingInfo()
    }
    guard isConnected, dashboard.ready, !dashboard.locked else { return }
    applyDashboardToTemplates()
    if activeDetailDrama?.cover == coverKey {
      refreshActiveDetailTemplateIfNeeded()
    }
  }

  private func makePosterCardSection(
    sectionHeader: String,
    entries: [CarPlayCardEntry],
    maxRowsBudget: Int
  ) -> CarPlayPosterSectionResult {
    let rowLimit = max(1, maxRowsBudget)
    var rowItems: [CPListImageRowItem] = []
    var start = 0

    if #available(iOS 26.0, *) {
      let elementsPerItem = CarPlayCardGridLayout.maxElementsPerRowItem(supportsMultipleLines: true)
      let cardSize = CPListImageRowItemCardElement.maximumFullHeightImageSize
      while start < entries.count && rowItems.count < rowLimit {
        let end = min(start + elementsPerItem, entries.count)
        let slice = Array(entries[start..<end])
        let cardElements = slice.map { entry -> CPListImageRowItemCardElement in
          let cover = CarPlayCoverLoader.shared.cachedImage(for: entry.drama.cover)
          let poster = CarPlayArtworkFactory.makePosterCardImage(
            cover: cover,
            title: entry.title,
            badgeText: entry.badge,
            footerText: nil,
            size: cardSize,
            scale: carDisplayScale,
            accentIndex: entry.accentIndex
          )
          let card = CPListImageRowItemCardElement(
            image: poster,
            showsImageFullHeight: true,
            title: entry.title,
            subtitle: entry.subtitle,
            tintColor: CarPlayArtworkFactory.cardTintColor(accentIndex: entry.accentIndex)
          )
          if #available(iOS 26.4, *), entry.directVideoPlay {
            let isPlayingNow = entry.isCurrentPlaying && (player?.timeControlStatus == .playing)
            let isFinished = entry.duration > 1 && entry.position >= entry.duration - 1
            let action: CPPlaybackConfiguration.Action = isPlayingNow ? .pause : (isFinished ? .replay : .play)
            card.playbackConfiguration = CPPlaybackConfiguration(
              preferredPresentation: .video,
              playbackAction: action,
              elapsedTime: CMTime(seconds: max(0, entry.position), preferredTimescale: 600),
              duration: CMTime(seconds: max(0, entry.duration), preferredTimescale: 600)
            )
          }
          return card
        }
        let rowTitle: String? = start == 0 ? sectionHeader : nil
        let rowItem = CPListImageRowItem(
          text: rowTitle,
          cardElements: cardElements,
          allowsMultipleLines: true
        )
        attachCardHandlers(to: rowItem, slice: slice)
        rowItems.append(rowItem)
        start = end
      }
      return CarPlayPosterSectionResult(
        section: CPListSection(items: rowItems, header: nil, sectionIndexTitle: nil),
        shownCount: start
      )
    }

    let perRow = CarPlayCardGridLayout.maxElementsPerRowItem(supportsMultipleLines: false)
    let gridSize = CPListImageRowItem.maximumImageSize
    while start < entries.count && rowItems.count < rowLimit {
      let end = min(start + perRow, entries.count)
      let slice = Array(entries[start..<end])
      let images = slice.map { entry -> UIImage in
        let cover = CarPlayCoverLoader.shared.cachedImage(for: entry.drama.cover)
        return CarPlayArtworkFactory.makePosterCardImage(
          cover: cover,
          title: entry.title,
          badgeText: entry.badge,
          footerText: entry.subtitle,
          size: gridSize,
          scale: carDisplayScale,
          accentIndex: entry.accentIndex
        )
      }
      let titles = slice.map(\.title)
      let rowTitle = start == 0 ? sectionHeader : ""
      let row: CPListImageRowItem
      if #available(iOS 17.4, *) {
        row = CPListImageRowItem(text: rowTitle, images: images, imageTitles: titles)
      } else {
        row = CPListImageRowItem(text: rowTitle, images: images)
      }
      attachCardHandlers(to: row, slice: slice)
      rowItems.append(row)
      start = end
    }
    return CarPlayPosterSectionResult(
      section: CPListSection(items: rowItems, header: nil, sectionIndexTitle: nil),
      shownCount: start
    )
  }

  private func attachCardHandlers(to rowItem: CPListImageRowItem, slice: [CarPlayCardEntry]) {
    rowItem.listImageRowHandler = { _, index, completion in
      Task { @MainActor in
        guard index >= 0 && index < slice.count else {
          completion()
          return
        }
        slice[index].onSelect(completion)
      }
    }
    rowItem.handler = { _, completion in
      Task { @MainActor in
        guard let first = slice.first else {
          completion()
          return
        }
        first.onSelect(completion)
      }
    }
  }

  private func makeDramaNavigationItem(
    drama: CarPlayDramaItem,
    accentIndex: Int,
    offlineOnly: Bool
  ) -> CPListItem {
    let badge = CarPlayArtworkFactory.makeBadgeImage(
      symbolName: "film.stack.fill",
      size: CPListItem.maximumImageSize,
      scale: carDisplayScale,
      accentIndex: accentIndex
    )
    let item = CPListItem(
      text: drama.title,
      detailText: drama.subtitleText,
      image: badge,
      accessoryImage: nil,
      accessoryType: .disclosureIndicator
    )
    item.isPlaying = (currentDrama?.id == drama.id) && (player?.timeControlStatus == .playing)
    item.handler = { [weak self] _, completion in
      Task { @MainActor in
        self?.openDramaDetail(drama: drama, offlineOnly: offlineOnly, completion: completion)
      }
    }
    return item
  }

  private func makeSingleItemSection(title: String, subtitle: String) -> CPListSection {
    CPListSection(items: [makePlaceholderItem(title: title, subtitle: subtitle)])
  }

  private func makePlaceholderItem(title: String, subtitle: String) -> CPListItem {
    let item = CPListItem(text: title, detailText: subtitle)
    item.handler = { _, completion in
      completion()
    }
    return item
  }

  private func applyPlaybackConfiguration(
    to item: CPListItem,
    isCurrentItem: Bool,
    position: Double,
    duration: Double
  ) {
    guard #available(iOS 26.4, *) else { return }
    let isPlayingNow = isCurrentItem && (player?.timeControlStatus == .playing)
    let isFinished = duration > 1 && position >= duration - 1
    let action: CPPlaybackConfiguration.Action
    if isPlayingNow {
      action = .pause
    } else if isFinished {
      action = .replay
    } else {
      action = .play
    }
    let elapsedCm = CMTime(seconds: max(0, position), preferredTimescale: 600)
    let durationCm = CMTime(seconds: max(0, duration), preferredTimescale: 600)
    item.playbackConfiguration = CPPlaybackConfiguration(
      preferredPresentation: .video,
      playbackAction: action,
      elapsedTime: elapsedCm,
      duration: durationCm
    )
  }

  // MARK: - Search Template

  private func openSearchTemplate() {
    guard let controller = interfaceController else { return }
    if let sessionConfiguration, sessionConfiguration.limitedUserInterfaces.contains(.keyboard) {
      presentAlert(title: "行驶安全限制", message: "车辆行驶期间暂不可使用键盘搜索，请在安全驻车后使用。")
      return
    }
    let search = CPSearchTemplate()
    search.delegate = self
    controller.pushTemplate(search, animated: true) { _, _ in }
  }

  nonisolated func searchTemplate(
    _ searchTemplate: CPSearchTemplate,
    updatedSearchText searchText: String,
    completionHandler: @escaping ([CPListItem]) -> Void
  ) {
    Task { @MainActor in
      self.performSearch(query: searchText, completionHandler: completionHandler)
    }
  }

  nonisolated func searchTemplate(
    _ searchTemplate: CPSearchTemplate,
    selectedResult item: CPListItem,
    completionHandler: @escaping () -> Void
  ) {
    Task { @MainActor in
      if let drama = item.userInfo as? CarPlayDramaBox {
        self.openDramaDetail(drama: drama.item, offlineOnly: false, completion: completionHandler)
      } else {
        completionHandler()
      }
    }
  }

  nonisolated func searchTemplateSearchButtonPressed(_ searchTemplate: CPSearchTemplate) {
    Task { @MainActor in
      guard let controller = self.interfaceController, !self.latestSearchItems.isEmpty else { return }
      let maxItems = max(6, Int(CPListTemplate.maximumItemCount))
      let items = self.latestSearchItems.prefix(maxItems).enumerated().map { idx, drama in
        self.makeDramaNavigationItem(drama: drama, accentIndex: idx, offlineOnly: false)
      }
      let resultList = CPListTemplate(title: "搜索结果", sections: [CPListSection(items: items)])
      controller.pushTemplate(resultList, animated: true) { _, _ in }
    }
  }

  private func performSearch(query: String, completionHandler: @escaping ([CPListItem]) -> Void) {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, let channel else {
      latestSearchItems = []
      completionHandler([])
      return
    }
    searchGeneration &+= 1
    let ticket = searchGeneration
    channel.invokeMethod("search", arguments: ["query": trimmed]) { [weak self] response in
      Task { @MainActor in
        guard let self else {
          completionHandler([])
          return
        }
        guard ticket == self.searchGeneration else {
          completionHandler([])
          return
        }
        let rows = (response as? [[String: Any]] ?? []).compactMap(CarPlayDramaItem.init)
        self.latestSearchItems = rows
        let maxItems = max(6, Int(CPListTemplate.maximumItemCount))
        let items = rows.prefix(maxItems).enumerated().map { idx, drama -> CPListItem in
          let badge = CarPlayArtworkFactory.makeBadgeImage(
            symbolName: "play.tv.fill",
            size: CPListItem.maximumImageSize,
            scale: self.carDisplayScale,
            accentIndex: idx
          )
          let item = CPListItem(text: drama.title, detailText: drama.subtitleText, image: badge)
          item.userInfo = CarPlayDramaBox(drama)
          return item
        }
        completionHandler(items)
      }
    }
  }

  // MARK: - Drama Detail & Episode Selection

  private func openDramaDetail(
    drama: CarPlayDramaItem,
    offlineOnly: Bool,
    completion: @escaping () -> Void
  ) {
    guard let channel, let controller = interfaceController else {
      completion()
      return
    }
    channel.invokeMethod(
      "getDramaDetail",
      arguments: [
        "drama": drama.rawPayload,
        "offlineOnly": offlineOnly,
      ]
    ) { [weak self] response in
      Task { @MainActor in
        defer { completion() }
        guard let self else { return }
        if let err = response as? FlutterError {
          self.presentAlert(title: "加载剧集失败", message: err.message ?? "请检查网络连接后重试")
          return
        }
        guard let dict = response as? [String: Any],
              let detail = CarPlayDramaDetailPayload(dict: dict, fallbackDrama: drama) else {
          self.presentAlert(title: "暂无可播剧集", message: "未获取到该短剧的剧集列表")
          return
        }
        self.activeDetailDrama = detail.drama
        self.activeDetailEpisodes = detail.episodes
        self.activeDetailPayload = detail
        self.activeDetailOfflineOnly = offlineOnly
        let listTemplate = self.buildDramaDetailTemplate(detail: detail, offlineOnly: offlineOnly)
        self.activeEpisodeListTemplate = listTemplate
        controller.pushTemplate(listTemplate, animated: true) { _, _ in }
      }
    }
  }

  private func refreshActiveDetailTemplateIfNeeded() {
    guard isConnected,
          let listTemplate = activeEpisodeListTemplate,
          let detail = activeDetailPayload,
          let controller = interfaceController,
          controller.templates.contains(where: { $0 === listTemplate }) else {
      return
    }
    listTemplate.updateSections(
      buildDramaDetailSections(detail: detail, offlineOnly: activeDetailOfflineOnly)
    )
    if #available(iOS 26.4, *) {
      listTemplate.listHeader = buildDramaDetailHeader(detail: detail, offlineOnly: activeDetailOfflineOnly)
    }
  }

  private func buildDramaDetailTemplate(
    detail: CarPlayDramaDetailPayload,
    offlineOnly: Bool
  ) -> CPListTemplate {
    let sections = buildDramaDetailSections(detail: detail, offlineOnly: offlineOnly)
    let listTemplate = CPListTemplate(title: detail.drama.title, sections: sections)
    if #available(iOS 26.4, *) {
      listTemplate.listHeader = buildDramaDetailHeader(detail: detail, offlineOnly: offlineOnly)
    }
    return listTemplate
  }

  private func buildDramaDetailSections(
    detail: CarPlayDramaDetailPayload,
    offlineOnly: Bool
  ) -> [CPListSection] {
    let targetEpisode = detail.watchedEpisode > 0
      ? detail.watchedEpisode
      : (detail.episodes.first?.number ?? 1)
    let maxItems = max(6, Int(CPListTemplate.maximumItemCount))
    let maxSections = max(1, Int(CPListTemplate.maximumSectionCount))

    var sections: [CPListSection] = []
    let quickResumeTitle = detail.watchedEpisode > 0
      ? "继续播放 第 \(targetEpisode) 集"
      : "立即播放 第 \(targetEpisode) 集"
    let quickResumeSubtitle = supportsVideoPlayback
      ? "驻车状态将直接打开车载视频画面"
      : "当前连接以车载音频模式播放"
    let quickBadge = CarPlayArtworkFactory.makeBadgeImage(
      symbolName: "play.circle.fill",
      size: CPListItem.maximumImageSize,
      scale: carDisplayScale,
      accentIndex: 0
    )
    let quickItem = CPListItem(
      text: quickResumeTitle,
      detailText: quickResumeSubtitle,
      image: quickBadge,
      accessoryImage: nil,
      accessoryType: .none
    )
    let isTargetCurrent = currentDrama?.id == detail.drama.id && currentEpisodeNumber == targetEpisode
    quickItem.isPlaying = isTargetCurrent && (player?.timeControlStatus == .playing)
    applyPlaybackConfiguration(
      to: quickItem,
      isCurrentItem: isTargetCurrent,
      position: detail.watchedEpisode == targetEpisode ? detail.watchedPosition : 0,
      duration: detail.watchedEpisode == targetEpisode ? detail.watchedDuration : 0
    )
    quickItem.handler = { [weak self] _, done in
      Task { @MainActor in
        self?.startPlayback(
          drama: detail.drama,
          episodeNumber: targetEpisode,
          preferOffline: offlineOnly,
          completion: done
        )
      }
    }
    sections.append(CPListSection(items: [quickItem], header: "快捷操作", sectionIndexTitle: nil))

    if CarPlayEpisodeChunker.requiresRangeBuckets(
      totalEpisodes: detail.episodes.count,
      maxItemLimit: maxItems,
      reservedTopItems: 1
    ) {
      let maxBuckets = min(max(1, maxItems - 1), max(1, maxSections > 1 ? maxItems - 1 : maxItems - 1))
      let buckets = CarPlayEpisodeChunker.buildBuckets(
        episodes: detail.episodes,
        bucketSize: max(10, min(20, maxItems - 1)),
        maxBuckets: maxBuckets
      )
      let bucketItems = buckets.map { bucket -> CPListItem in
        let containsCurrent = currentDrama?.id == detail.drama.id &&
          bucket.episodes.contains(where: { $0.number == currentEpisodeNumber })
        let item = CPListItem(
          text: bucket.title,
          detailText: "共 \(bucket.episodes.count) 集",
          image: nil,
          accessoryImage: nil,
          accessoryType: .disclosureIndicator
        )
        item.isPlaying = containsCurrent && (player?.timeControlStatus == .playing)
        item.handler = { [weak self] _, done in
          Task { @MainActor in
            defer { done() }
            self?.pushEpisodeBucket(
              drama: detail.drama,
              bucket: bucket,
              watchedEpisode: detail.watchedEpisode,
              watchedPosition: detail.watchedPosition,
              watchedDuration: detail.watchedDuration,
              offlineOnly: offlineOnly
            )
          }
        }
        return item
      }
      sections.append(CPListSection(items: bucketItems, header: "选集区间（共 \(detail.episodes.count) 集）", sectionIndexTitle: nil))
    } else {
      let episodeItems = detail.episodes.map { ep in
        makeEpisodeListItem(
          drama: detail.drama,
          episode: ep,
          watchedEpisode: detail.watchedEpisode,
          watchedPosition: detail.watchedPosition,
          watchedDuration: detail.watchedDuration,
          offlineOnly: offlineOnly
        )
      }
      sections.append(CPListSection(items: episodeItems, header: "全部剧集（共 \(detail.episodes.count) 集）", sectionIndexTitle: nil))
    }

    return sections
  }

  @available(iOS 26.4, *)
  private func buildDramaDetailHeader(
    detail: CarPlayDramaDetailPayload,
    offlineOnly: Bool
  ) -> CPListTemplateDetailsHeader {
    let targetEpisode = detail.watchedEpisode > 0
      ? detail.watchedEpisode
      : (detail.episodes.first?.number ?? 1)
    let cachedCover = CarPlayCoverLoader.shared.cachedImage(for: detail.drama.cover)
    let thumbImage = CarPlayArtworkFactory.makePosterCardImage(
      cover: cachedCover,
      title: detail.drama.title,
      badgeText: detail.drama.category,
      footerText: nil,
      size: CGSize(width: 160, height: 160),
      scale: carDisplayScale,
      accentIndex: 0
    )
    let thumbnail = CPThumbnailImage(image: thumbImage)
    let buttonIcon = UIImage(systemName: "play.fill") ?? thumbImage
    let playBtn = CPButton(image: buttonIcon) { [weak self] _ in
      Task { @MainActor in
        self?.startPlayback(
          drama: detail.drama,
          episodeNumber: targetEpisode,
          preferOffline: offlineOnly,
          completion: nil
        )
      }
    }
    playBtn.title = detail.watchedEpisode > 0 ? "续播第\(targetEpisode)集" : "播放第1集"
    let header = CPListTemplateDetailsHeader(
      thumbnail: thumbnail,
      title: detail.drama.title,
      subtitle: "\(detail.drama.subtitleText) · \(supportsVideoPlayback ? "驻车视频就绪" : "车载视频/音频自适应")",
      actionButtons: [playBtn]
    )
    header.wantsAdaptiveBackgroundStyle = true
    header.playbackConfiguration = CPPlaybackConfiguration(
      preferredPresentation: .video,
      playbackAction: .play,
      elapsedTime: CMTime(
        seconds: detail.watchedEpisode == targetEpisode ? detail.watchedPosition : 0,
        preferredTimescale: 600
      ),
      duration: CMTime(
        seconds: detail.watchedEpisode == targetEpisode ? detail.watchedDuration : 0,
        preferredTimescale: 600
      )
    )
    return header
  }

  private func pushEpisodeBucket(
    drama: CarPlayDramaItem,
    bucket: CarPlayEpisodeChunker.RangeBucket,
    watchedEpisode: Int,
    watchedPosition: Double,
    watchedDuration: Double,
    offlineOnly: Bool
  ) {
    guard let controller = interfaceController else { return }
    let maxItems = max(6, Int(CPListTemplate.maximumItemCount))
    let items = bucket.episodes.prefix(maxItems).map { ep in
      makeEpisodeListItem(
        drama: drama,
        episode: ep,
        watchedEpisode: watchedEpisode,
        watchedPosition: watchedPosition,
        watchedDuration: watchedDuration,
        offlineOnly: offlineOnly
      )
    }
    let subTemplate = CPListTemplate(
      title: "\(drama.title) · \(bucket.title)",
      sections: [CPListSection(items: items, header: bucket.title, sectionIndexTitle: nil)]
    )
    controller.pushTemplate(subTemplate, animated: true) { _, _ in }
  }

  private func makeEpisodeListItem(
    drama: CarPlayDramaItem,
    episode: CarPlayEpisodeItem,
    watchedEpisode: Int,
    watchedPosition: Double,
    watchedDuration: Double,
    offlineOnly: Bool
  ) -> CPListItem {
    let isCurrent = currentDrama?.id == drama.id && currentEpisodeNumber == episode.number
    var detailParts: [String] = []
    if episode.downloaded {
      detailParts.append("已下载")
    }
    if watchedEpisode == episode.number && watchedPosition > 1 {
      detailParts.append("上次看到 \(CarPlayTimeFormatter.format(seconds: watchedPosition))")
    }
    if detailParts.isEmpty {
      detailParts.append(supportsVideoPlayback ? "视频播放" : "音频播放")
    }
    let item = CPListItem(
      text: episode.displayLabel,
      detailText: detailParts.joined(separator: " · "),
      image: nil,
      accessoryImage: nil,
      accessoryType: .none
    )
    item.isPlaying = isCurrent && (player?.timeControlStatus == .playing)
    applyPlaybackConfiguration(
      to: item,
      isCurrentItem: isCurrent,
      position: watchedEpisode == episode.number ? watchedPosition : 0,
      duration: watchedEpisode == episode.number ? watchedDuration : 0
    )
    item.handler = { [weak self] _, done in
      Task { @MainActor in
        self?.startPlayback(
          drama: drama,
          episodeNumber: episode.number,
          preferOffline: offlineOnly || episode.downloaded,
          completion: done
        )
      }
    }
    return item
  }

  // MARK: - Video Playback & System Media Session

  func startPlayback(
    drama: CarPlayDramaItem,
    episodeNumber: Int,
    preferOffline: Bool,
    completion: (() -> Void)?
  ) {
    onRequestSessionConfigurationRefresh?()
    if currentDrama?.id == drama.id && currentEpisodeNumber == episodeNumber,
       let existingPlayer = player, existingPlayer.currentItem != nil {
      if hostPlayerViewController?.view.window == nil {
        attachVideoHostLayer(for: existingPlayer)
      }
      if existingPlayer.timeControlStatus != .playing {
        configureCarPlayAudioSession()
        existingPlayer.playImmediately(atRate: currentPlaybackRate)
      }
      updateNowPlayingInfo()
      if !supportsVideoPlayback {
        presentNowPlayingIfNeeded()
      }
      completion?()
      return
    }

    guard let channel else {
      completion?()
      presentAlert(title: "播放引擎未就绪", message: "请稍候重试")
      return
    }

    reportCurrentProgress(force: true)
    playbackTicket &+= 1
    let ticket = playbackTicket

    channel.invokeMethod("pauseInAppPlayer", arguments: nil)

    channel.invokeMethod(
      "resolvePlayback",
      arguments: [
        "drama": drama.rawPayload,
        "episodeNumber": episodeNumber,
        "preferOffline": preferOffline,
      ]
    ) { [weak self] response in
      Task { @MainActor in
        defer { completion?() }
        guard let self, ticket == self.playbackTicket else { return }
        if let err = response as? FlutterError {
          self.presentAlert(title: "无法播放第 \(episodeNumber) 集", message: err.message ?? "解析视频地址失败")
          return
        }
        guard let dict = response as? [String: Any],
              let resolved = CarPlayResolvedPlayback(dict: dict, fallbackDrama: drama) else {
          self.presentAlert(title: "无法播放第 \(episodeNumber) 集", message: "未取得有效视频流地址")
          return
        }
        self.launchAVPlayer(with: resolved, preferOffline: preferOffline, ticket: ticket)
      }
    }
  }

  private func launchAVPlayer(
    with resolved: CarPlayResolvedPlayback,
    preferOffline: Bool,
    ticket: UInt64
  ) {
    tearDownPlayerObservers()

    currentDrama = resolved.drama
    currentEpisodeNumber = resolved.episodeNumber
    currentEpisodeTitle = resolved.episodeTitle
    if !resolved.episodes.isEmpty {
      currentEpisodes = resolved.episodes
    } else if activeDetailDrama?.id == resolved.drama.id && !activeDetailEpisodes.isEmpty {
      currentEpisodes = activeDetailEpisodes
    }
    currentAutoAdvance = resolved.autoAdvance
    currentPlaybackRate = resolved.speed
    preferOfflineForCurrentDrama = preferOffline
    lastProgressReportTime = 0

    let cachedCover = CarPlayCoverLoader.shared.cachedImage(for: resolved.drama.cover)
    let artworkImg = cachedCover ?? CarPlayArtworkFactory.makePosterCardImage(
      cover: nil,
      title: resolved.drama.title,
      badgeText: "第 \(resolved.episodeNumber) 集",
      footerText: resolved.episodeTitle,
      size: CGSize(width: 512, height: 512),
      scale: 2.0,
      accentIndex: resolved.episodeNumber
    )
    nowPlayingArtwork = MPMediaItemArtwork(boundsSize: artworkImg.size) { _ in artworkImg }

    configureCarPlayAudioSession()

    activeResourceLoader?.invalidate()
    activeResourceLoader = nil

    let asset: AVURLAsset
    if !resolved.url.isFileURL && !resolved.headers.isEmpty {
      asset = AVURLAsset(
        url: resolved.url,
        options: ["AVURLAssetHTTPHeaderFieldsKey": resolved.headers]
      )
    } else {
      asset = AVURLAsset(url: resolved.url)
    }
    let item = AVPlayerItem(asset: asset)
    item.externalMetadata = buildExternalMetadata(drama: resolved.drama, episodeNumber: resolved.episodeNumber, episodeTitle: resolved.episodeTitle)

    let avPlayer: AVPlayer
    if let existing = player {
      existing.replaceCurrentItem(with: item)
      avPlayer = existing
    } else {
      avPlayer = AVPlayer(playerItem: item)
      player = avPlayer
    }

    avPlayer.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
    avPlayer.allowsExternalPlayback = true
    avPlayer.usesExternalPlaybackWhileExternalScreenIsActive = true
    avPlayer.preventsDisplaySleepDuringVideoPlayback = true
    avPlayer.automaticallyWaitsToMinimizeStalling = (activeResourceLoader == nil)
    if #available(iOS 16.0, *) {
      avPlayer.defaultRate = currentPlaybackRate
    }
    if #available(iOS 26.0, *) {
      AVRoutingPlaybackArbiter.shared().preferredParticipantForExternalPlayback = avPlayer
    }
    attachVideoHostLayer(for: avPlayer)
    configureNowPlayingSessionIfNeeded(for: avPlayer)
    registerRemoteCommandsIfNeeded()
    observeAudioInterruptionsIfNeeded()
    externalPlaybackObservation = avPlayer.observe(\.isExternalPlaybackActive, options: [.initial, .new]) { [weak self] observed, _ in
      Task { @MainActor in
        guard let self else { return }
        if observed.isExternalPlaybackActive {
          self.fallbackNowPlayingTask?.cancel()
          self.fallbackNowPlayingTask = nil
        }
        self.updateNowPlayingInfo()
      }
    }

    itemStatusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] observedItem, _ in
      Task { @MainActor in
        guard let self, ticket == self.playbackTicket else { return }
        switch observedItem.status {
        case .readyToPlay:
          if resolved.resumePosition > 1.0 {
            let dur = observedItem.duration.seconds
            let safeTarget = (dur.isFinite && dur > 2.0)
              ? min(resolved.resumePosition, max(0, dur - 2.0))
              : resolved.resumePosition
            let cm = CMTime(seconds: safeTarget, preferredTimescale: 600)
            avPlayer.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
              Task { @MainActor in
                guard let self, ticket == self.playbackTicket else { return }
                avPlayer.playImmediately(atRate: self.currentPlaybackRate)
                self.updateNowPlayingInfo()
              }
            }
          } else {
            avPlayer.playImmediately(atRate: self.currentPlaybackRate)
            self.updateNowPlayingInfo()
          }
        case .failed:
          let msg = observedItem.error?.localizedDescription ?? "视频流加载失败"
          self.presentAlert(title: "播放失败", message: msg)
        case .unknown:
          break
        @unknown default:
          break
        }
      }
    }

    timeControlObservation = avPlayer.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
      Task { @MainActor in
        guard let self else { return }
        self.updateNowPlayingInfo()
        if avPlayer.timeControlStatus == .paused {
          self.reportCurrentProgress(force: true)
        }
      }
    }

    timeObserverToken = avPlayer.addPeriodicTimeObserver(
      forInterval: CMTime(seconds: 1.0, preferredTimescale: 600),
      queue: .main
    ) { [weak self] _ in
      Task { @MainActor in
        guard let self else { return }
        self.updateNowPlayingInfo()
        let now = ProcessInfo.processInfo.systemUptime
        if now - self.lastProgressReportTime >= 5.0 {
          self.lastProgressReportTime = now
          self.reportCurrentProgress(force: false)
        }
      }
    }

    itemEndObserver = NotificationCenter.default.addObserver(
      forName: .AVPlayerItemDidPlayToEndTime,
      object: item,
      queue: .main
    ) { [weak self] _ in
      Task { @MainActor in
        self?.handleEpisodeCompleted()
      }
    }

    updateNowPlayingInfo()
    fallbackNowPlayingTask?.cancel()
    fallbackNowPlayingTask = nil
    if !supportsVideoPlayback {
      presentNowPlayingIfNeeded()
    }
    applyDashboardToTemplates()
  }

  private func buildExternalMetadata(
    drama: CarPlayDramaItem,
    episodeNumber: Int,
    episodeTitle: String
  ) -> [AVMetadataItem] {
    let titleItem = AVMutableMetadataItem()
    titleItem.identifier = .commonIdentifierTitle
    titleItem.value = "\(drama.title) · 第 \(episodeNumber) 集" as (NSCopying & NSObjectProtocol)
    titleItem.extendedLanguageTag = "und"

    let subtitleItem = AVMutableMetadataItem()
    subtitleItem.identifier = .iTunesMetadataTrackSubTitle
    subtitleItem.value = episodeTitle as (NSCopying & NSObjectProtocol)
    subtitleItem.extendedLanguageTag = "und"

    var items: [AVMetadataItem] = [titleItem, subtitleItem]
    if !drama.summary.isEmpty {
      let descItem = AVMutableMetadataItem()
      descItem.identifier = .commonIdentifierDescription
      descItem.value = drama.summary as (NSCopying & NSObjectProtocol)
      descItem.extendedLanguageTag = "und"
      items.append(descItem)
    }
    return items
  }

  private func configureCarPlayAudioSession() {
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playback, mode: .moviePlayback, policy: .longFormVideo)
      try session.setActive(true)
    } catch {
      do {
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try AVAudioSession.sharedInstance().setActive(true)
      } catch {}
    }
  }

  private func presentNowPlayingIfNeeded() {
    guard let controller = interfaceController else { return }
    if controller.topTemplate === CPNowPlayingTemplate.shared {
      return
    }
    if controller.templates.contains(where: { $0 === CPNowPlayingTemplate.shared }) {
      return
    }
    controller.pushTemplate(CPNowPlayingTemplate.shared, animated: true) { _, _ in }
  }

  private func handleEpisodeCompleted() {
    reportCurrentProgress(force: true)
    guard currentAutoAdvance, let drama = currentDrama else {
      updateNowPlayingInfo()
      return
    }
    if let nextEp = nextEpisodeNumber() {
      startPlayback(
        drama: drama,
        episodeNumber: nextEp,
        preferOffline: preferOfflineForCurrentDrama,
        completion: nil
      )
    } else {
      updateNowPlayingInfo()
    }
  }

  private func nextEpisodeNumber() -> Int? {
    if !currentEpisodes.isEmpty {
      if let idx = currentEpisodes.firstIndex(where: { $0.number == currentEpisodeNumber }),
         idx + 1 < currentEpisodes.count {
        return currentEpisodes[idx + 1].number
      }
      if let greater = currentEpisodes.first(where: { $0.number > currentEpisodeNumber }) {
        return greater.number
      }
      return nil
    }
    if let total = currentDrama?.episodes, total > 0, currentEpisodeNumber < total {
      return currentEpisodeNumber + 1
    }
    return nil
  }

  private func previousEpisodeNumber() -> Int? {
    if !currentEpisodes.isEmpty {
      if let idx = currentEpisodes.firstIndex(where: { $0.number == currentEpisodeNumber }),
         idx > 0 {
        return currentEpisodes[idx - 1].number
      }
      if let prev = currentEpisodes.last(where: { $0.number < currentEpisodeNumber }) {
        return prev.number
      }
      return nil
    }
    if currentEpisodeNumber > 1 {
      return currentEpisodeNumber - 1
    }
    return nil
  }

  private func cyclePlaybackRate() {
    let nextRate: Float
    if let idx = availableRates.firstIndex(where: { abs($0 - currentPlaybackRate) < 0.05 }) {
      nextRate = availableRates[(idx + 1) % availableRates.count]
    } else {
      nextRate = 1.0
    }
    currentPlaybackRate = nextRate
    if #available(iOS 16.0, *) {
      player?.defaultRate = nextRate
    }
    if player?.timeControlStatus == .playing {
      player?.rate = nextRate
    }
    updateNowPlayingInfo()
  }

  private func updateNowPlayingInfo() {
    guard let drama = currentDrama, let avPlayer = player else { return }
    let currentSeconds = avPlayer.currentTime().seconds
    let elapsed = currentSeconds.isFinite && currentSeconds >= 0 ? currentSeconds : 0
    let itemDuration = avPlayer.currentItem?.duration.seconds ?? 0
    let duration = itemDuration.isFinite && itemDuration > 0 ? itemDuration : 0
    let isPlaying = avPlayer.timeControlStatus == .playing

    var info: [String: Any] = [
      MPMediaItemPropertyTitle: "第 \(currentEpisodeNumber) 集 · \(currentEpisodeTitle)",
      MPMediaItemPropertyArtist: drama.title,
      MPMediaItemPropertyAlbumTitle: drama.title,
      MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
      MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
      MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? currentPlaybackRate : 0.0,
      MPNowPlayingInfoPropertyDefaultPlaybackRate: currentPlaybackRate,
    ]
    if duration > 0 {
      info[MPMediaItemPropertyPlaybackDuration] = duration
    }
    if let artwork = nowPlayingArtwork {
      info[MPMediaItemPropertyArtwork] = artwork
    }
    let finalInfo: [String: Any] = {
      var updated = info
      updated[MPNowPlayingInfoPropertyIsLiveStream] = false
      return updated
    }()
    MPNowPlayingInfoCenter.default().nowPlayingInfo = finalInfo
    if #available(iOS 13.0, *) {
      MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused
    }

    if #available(iOS 16.0, *), let session = nowPlayingSessionStorage as? MPNowPlayingSession {
      session.nowPlayingInfoCenter.nowPlayingInfo = finalInfo
      session.nowPlayingInfoCenter.playbackState = isPlaying ? .playing : .paused
      let center = session.remoteCommandCenter
      center.nextTrackCommand.isEnabled = nextEpisodeNumber() != nil
      center.previousTrackCommand.isEnabled = previousEpisodeNumber() != nil
      if !session.isActive && session.canBecomeActive {
        session.becomeActiveIfPossible { _ in }
      }
    } else {
      let center = MPRemoteCommandCenter.shared()
      center.nextTrackCommand.isEnabled = nextEpisodeNumber() != nil
      center.previousTrackCommand.isEnabled = previousEpisodeNumber() != nil
    }
  }

  private func reportCurrentProgress(force: Bool) {
    guard let channel, let drama = currentDrama, let avPlayer = player, currentEpisodeNumber > 0 else {
      return
    }
    let pos = avPlayer.currentTime().seconds
    let dur = avPlayer.currentItem?.duration.seconds ?? 0
    guard pos.isFinite && dur.isFinite && pos >= 0 && dur > 0.5 else { return }
    channel.invokeMethod(
      "reportProgress",
      arguments: [
        "drama": drama.rawPayload,
        "episodeNumber": currentEpisodeNumber,
        "position": min(pos, dur),
        "duration": dur,
        "force": force,
      ]
    )
  }

  func stopPlayback(reportFinalProgress: Bool) {
    if reportFinalProgress {
      reportCurrentProgress(force: true)
    }
    playbackTicket &+= 1
    fallbackNowPlayingTask?.cancel()
    fallbackNowPlayingTask = nil
    tearDownPlayerObservers()
    activeResourceLoader?.invalidate()
    activeResourceLoader = nil
    detachVideoHostLayer()
    if #available(iOS 26.0, *),
       let currentPlayer = player,
       let preferred = AVRoutingPlaybackArbiter.shared().preferredParticipantForExternalPlayback as AnyObject?,
       preferred === currentPlayer {
      AVRoutingPlaybackArbiter.shared().preferredParticipantForExternalPlayback = nil
    }
    player?.pause()
    player?.replaceCurrentItem(with: nil)
    player = nil
    currentDrama = nil
    currentEpisodeNumber = 0
    currentEpisodeTitle = ""
    unregisterRemoteCommands()
    if #available(iOS 16.0, *), let session = nowPlayingSessionStorage as? MPNowPlayingSession {
      session.nowPlayingInfoCenter.nowPlayingInfo = nil
      session.nowPlayingInfoCenter.playbackState = .stopped
    }
    nowPlayingSessionStorage = nil
    if let obs = audioInterruptionObserver {
      NotificationCenter.default.removeObserver(obs)
      audioInterruptionObserver = nil
    }
    MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    if #available(iOS 13.0, *) {
      MPNowPlayingInfoCenter.default().playbackState = .stopped
    }
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }

  private func observeAppBecomingActiveIfNeeded() {
    guard appBecomeActiveObserver == nil else { return }
    appBecomeActiveObserver = NotificationCenter.default.addObserver(
      forName: UIApplication.didBecomeActiveNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      Task { @MainActor in
        guard let self,
              let avPlayer = self.player,
              avPlayer.currentItem != nil,
              self.hostPlayerViewController?.view.window == nil else {
          return
        }
        self.attachVideoHostLayer(for: avPlayer)
      }
    }
  }

  private func configureNowPlayingSessionIfNeeded(for avPlayer: AVPlayer) {
    guard #available(iOS 16.0, *) else { return }
    if let existing = nowPlayingSessionStorage as? MPNowPlayingSession,
       existing.players.contains(where: { $0 === avPlayer }) {
      if !existing.isActive && existing.canBecomeActive {
        existing.becomeActiveIfPossible { _ in }
      }
      return
    }
    unregisterRemoteCommands()
    let session = MPNowPlayingSession(players: [avPlayer])
    session.automaticallyPublishesNowPlayingInfo = false
    nowPlayingSessionStorage = session
    session.becomeActiveIfPossible { _ in }
  }

  private func attachVideoHostLayer(for avPlayer: AVPlayer) {
    if let existingPVC = hostPlayerViewController {
      existingPVC.player = avPlayer
      if existingPVC.view.window != nil {
        return
      }
    }
    guard let rootVC = activePhoneRootViewController() else {
      videoHostLayer.player = avPlayer
      videoHostLayer.videoGravity = .resizeAspect
      videoHostLayer.frame = CGRect(x: 0, y: 0, width: 16, height: 9)
      return
    }

    hostPlayerViewController?.willMove(toParent: nil)
    hostPlayerViewController?.view.removeFromSuperview()
    hostPlayerViewController?.removeFromParent()
    hostPlayerViewController = nil
    videoHostLayer.removeFromSuperlayer()
    videoHostLayer.player = nil
    videoHostContainerView?.removeFromSuperview()
    videoHostContainerView = nil

    let pvc = AVPlayerViewController()
    pvc.player = avPlayer
    pvc.showsPlaybackControls = false
    pvc.allowsPictureInPicturePlayback = false
    if #available(iOS 14.2, *) {
      pvc.canStartPictureInPictureAutomaticallyFromInline = false
    }
    pvc.updatesNowPlayingInfoCenter = false
    pvc.videoGravity = .resizeAspect
    pvc.view.frame = CGRect(x: 0, y: 0, width: 16, height: 9)
    pvc.view.alpha = 0.02
    pvc.view.backgroundColor = .clear
    pvc.view.isUserInteractionEnabled = false
    pvc.view.accessibilityElementsHidden = true

    rootVC.addChild(pvc)
    rootVC.view.insertSubview(pvc.view, at: 0)
    pvc.didMove(toParent: rootVC)
    hostPlayerViewController = pvc
  }

  private func detachVideoHostLayer() {
    hostPlayerViewController?.willMove(toParent: nil)
    hostPlayerViewController?.player = nil
    hostPlayerViewController?.view.removeFromSuperview()
    hostPlayerViewController?.removeFromParent()
    hostPlayerViewController = nil
    videoHostLayer.removeFromSuperlayer()
    videoHostLayer.player = nil
    videoHostContainerView?.removeFromSuperview()
    videoHostContainerView = nil
  }

  private func activePhoneRootViewController() -> UIViewController? {
    for connectedScene in UIApplication.shared.connectedScenes {
      guard let windowScene = connectedScene as? UIWindowScene else { continue }
      for window in windowScene.windows where window.isKeyWindow || window.rootViewController != nil {
        if let rootVC = window.rootViewController {
          return rootVC
        }
      }
    }
    return nil
  }

  private func tearDownPlayerObservers() {
    if let token = timeObserverToken, let avPlayer = player {
      avPlayer.removeTimeObserver(token)
    }
    timeObserverToken = nil
    timeControlObservation?.invalidate()
    timeControlObservation = nil
    externalPlaybackObservation?.invalidate()
    externalPlaybackObservation = nil
    itemStatusObservation?.invalidate()
    itemStatusObservation = nil
    if let endObs = itemEndObserver {
      NotificationCenter.default.removeObserver(endObs)
      itemEndObserver = nil
    }
  }

  private func observeAudioInterruptionsIfNeeded() {
    guard audioInterruptionObserver == nil else { return }
    audioInterruptionObserver = NotificationCenter.default.addObserver(
      forName: AVAudioSession.interruptionNotification,
      object: AVAudioSession.sharedInstance(),
      queue: .main
    ) { [weak self] notification in
      let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
      let rawOpts = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
      Task { @MainActor in
        guard let self, let rawType,
              let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }
        switch type {
        case .began:
          self.player?.pause()
          self.updateNowPlayingInfo()
          self.reportCurrentProgress(force: true)
        case .ended:
          let options = AVAudioSession.InterruptionOptions(rawValue: rawOpts)
          if options.contains(.shouldResume) {
            self.configureCarPlayAudioSession()
            self.player?.playImmediately(atRate: self.currentPlaybackRate)
            self.updateNowPlayingInfo()
          }
        @unknown default:
          break
        }
      }
    }
  }

  private func registerRemoteCommandsIfNeeded() {
    let center: MPRemoteCommandCenter
    if #available(iOS 16.0, *), let session = nowPlayingSessionStorage as? MPNowPlayingSession {
      center = session.remoteCommandCenter
    } else {
      center = MPRemoteCommandCenter.shared()
    }
    let centerId = ObjectIdentifier(center)
    if !remoteCommandTokens.isEmpty && registeredCommandCenterId == centerId {
      return
    }
    if !remoteCommandTokens.isEmpty {
      unregisterRemoteCommands()
    }
    registeredCommandCenterId = centerId
    UIApplication.shared.beginReceivingRemoteControlEvents()

    center.playCommand.isEnabled = true
    let playToken = center.playCommand.addTarget { [weak self] _ in
      guard let self, self.isActivelyPlayingOrLoaded else { return .noActionableNowPlayingItem }
      self.configureCarPlayAudioSession()
      self.player?.playImmediately(atRate: self.currentPlaybackRate)
      self.updateNowPlayingInfo()
      return .success
    }
    remoteCommandTokens.append((center.playCommand, playToken))

    center.pauseCommand.isEnabled = true
    let pauseToken = center.pauseCommand.addTarget { [weak self] _ in
      guard let self, self.isActivelyPlayingOrLoaded else { return .noActionableNowPlayingItem }
      self.player?.pause()
      self.updateNowPlayingInfo()
      self.reportCurrentProgress(force: true)
      return .success
    }
    remoteCommandTokens.append((center.pauseCommand, pauseToken))

    center.togglePlayPauseCommand.isEnabled = true
    let toggleToken = center.togglePlayPauseCommand.addTarget { [weak self] _ in
      guard let self, let avPlayer = self.player, self.currentDrama != nil else {
        return .noActionableNowPlayingItem
      }
      if avPlayer.timeControlStatus == .playing {
        avPlayer.pause()
        self.reportCurrentProgress(force: true)
      } else {
        self.configureCarPlayAudioSession()
        avPlayer.playImmediately(atRate: self.currentPlaybackRate)
      }
      self.updateNowPlayingInfo()
      return .success
    }
    remoteCommandTokens.append((center.togglePlayPauseCommand, toggleToken))

    center.nextTrackCommand.isEnabled = true
    let nextToken = center.nextTrackCommand.addTarget { [weak self] _ in
      guard let self, let drama = self.currentDrama, let nextEp = self.nextEpisodeNumber() else {
        return .noSuchContent
      }
      self.startPlayback(
        drama: drama,
        episodeNumber: nextEp,
        preferOffline: self.preferOfflineForCurrentDrama,
        completion: nil
      )
      return .success
    }
    remoteCommandTokens.append((center.nextTrackCommand, nextToken))

    center.previousTrackCommand.isEnabled = true
    let prevToken = center.previousTrackCommand.addTarget { [weak self] _ in
      guard let self, let drama = self.currentDrama, let prevEp = self.previousEpisodeNumber() else {
        return .noSuchContent
      }
      self.startPlayback(
        drama: drama,
        episodeNumber: prevEp,
        preferOffline: self.preferOfflineForCurrentDrama,
        completion: nil
      )
      return .success
    }
    remoteCommandTokens.append((center.previousTrackCommand, prevToken))

    center.changePlaybackPositionCommand.isEnabled = true
    let seekToken = center.changePlaybackPositionCommand.addTarget { [weak self] event in
      guard let self, let avPlayer = self.player,
            let posEvent = event as? MPChangePlaybackPositionCommandEvent else {
        return .noActionableNowPlayingItem
      }
      let cm = CMTime(seconds: max(0, posEvent.positionTime), preferredTimescale: 600)
      avPlayer.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
        Task { @MainActor in
          self?.updateNowPlayingInfo()
          self?.reportCurrentProgress(force: true)
        }
      }
      return .success
    }
    remoteCommandTokens.append((center.changePlaybackPositionCommand, seekToken))

    center.skipForwardCommand.isEnabled = true
    center.skipForwardCommand.preferredIntervals = [10]
    let skipFwdToken = center.skipForwardCommand.addTarget { [weak self] event in
      guard let self, let avPlayer = self.player else { return .noActionableNowPlayingItem }
      let delta = (event as? MPSkipIntervalCommandEvent)?.interval ?? 10.0
      let cur = avPlayer.currentTime().seconds
      let dur = avPlayer.currentItem?.duration.seconds ?? .infinity
      let next = min(max(0, cur + delta), dur.isFinite ? dur : cur + delta)
      avPlayer.seek(to: CMTime(seconds: next, preferredTimescale: 600)) { [weak self] _ in
        Task { @MainActor in self?.updateNowPlayingInfo() }
      }
      return .success
    }
    remoteCommandTokens.append((center.skipForwardCommand, skipFwdToken))

    center.skipBackwardCommand.isEnabled = true
    center.skipBackwardCommand.preferredIntervals = [10]
    let skipBackToken = center.skipBackwardCommand.addTarget { [weak self] event in
      guard let self, let avPlayer = self.player else { return .noActionableNowPlayingItem }
      let delta = (event as? MPSkipIntervalCommandEvent)?.interval ?? 10.0
      let cur = avPlayer.currentTime().seconds
      let next = max(0, cur - delta)
      avPlayer.seek(to: CMTime(seconds: next, preferredTimescale: 600)) { [weak self] _ in
        Task { @MainActor in self?.updateNowPlayingInfo() }
      }
      return .success
    }
    remoteCommandTokens.append((center.skipBackwardCommand, skipBackToken))
  }

  private func unregisterRemoteCommands() {
    for (command, token) in remoteCommandTokens {
      command.removeTarget(token)
    }
    remoteCommandTokens.removeAll()
    registeredCommandCenterId = nil
  }

  // MARK: - CPNowPlayingTemplateObserver

  nonisolated func nowPlayingTemplateUpNextButtonTapped(_ nowPlayingTemplate: CPNowPlayingTemplate) {
    Task { @MainActor in
      self.presentCurrentDramaEpisodeSelector()
    }
  }

  nonisolated func nowPlayingTemplateAlbumArtistButtonTapped(_ nowPlayingTemplate: CPNowPlayingTemplate) {
    Task { @MainActor in
      self.presentCurrentDramaEpisodeSelector()
    }
  }

  private func presentCurrentDramaEpisodeSelector() {
    guard let drama = currentDrama, let controller = interfaceController else { return }
    if !currentEpisodes.isEmpty {
      let maxItems = max(6, Int(CPListTemplate.maximumItemCount))
      if CarPlayEpisodeChunker.requiresRangeBuckets(
        totalEpisodes: currentEpisodes.count,
        maxItemLimit: maxItems,
        reservedTopItems: 0
      ) {
        let buckets = CarPlayEpisodeChunker.buildBuckets(
          episodes: currentEpisodes,
          bucketSize: max(10, min(20, maxItems)),
          maxBuckets: maxItems
        )
        let items = buckets.map { bucket -> CPListItem in
          let hasCurrent = bucket.episodes.contains(where: { $0.number == currentEpisodeNumber })
          let item = CPListItem(
            text: bucket.title,
            detailText: hasCurrent ? "当前在播第 \(currentEpisodeNumber) 集" : "共 \(bucket.episodes.count) 集",
            image: nil,
            accessoryImage: nil,
            accessoryType: .disclosureIndicator
          )
          item.isPlaying = hasCurrent
          item.handler = { [weak self] _, done in
            Task { @MainActor in
              defer { done() }
              self?.pushEpisodeBucket(
                drama: drama,
                bucket: bucket,
                watchedEpisode: self?.currentEpisodeNumber ?? 0,
                watchedPosition: self?.player?.currentTime().seconds ?? 0,
                watchedDuration: self?.player?.currentItem?.duration.seconds ?? 0,
                offlineOnly: self?.preferOfflineForCurrentDrama ?? false
              )
            }
          }
          return item
        }
        let selector = CPListTemplate(title: "\(drama.title) · 选集", sections: [CPListSection(items: items)])
        controller.pushTemplate(selector, animated: true) { _, _ in }
      } else {
        let items = currentEpisodes.prefix(maxItems).map { ep in
          makeEpisodeListItem(
            drama: drama,
            episode: ep,
            watchedEpisode: currentEpisodeNumber,
            watchedPosition: player?.currentTime().seconds ?? 0,
            watchedDuration: player?.currentItem?.duration.seconds ?? 0,
            offlineOnly: preferOfflineForCurrentDrama
          )
        }
        let selector = CPListTemplate(title: "\(drama.title) · 选集", sections: [CPListSection(items: items)])
        controller.pushTemplate(selector, animated: true) { _, _ in }
      }
    } else {
      openDramaDetail(drama: drama, offlineOnly: preferOfflineForCurrentDrama) {}
    }
  }

  nonisolated func templateWillAppear(_ aTemplate: CPTemplate, animated: Bool) {
    Task { @MainActor in
      if let activeEpisodeListTemplate = self.activeEpisodeListTemplate,
         let templates = self.interfaceController?.templates,
         !templates.contains(where: { $0 === activeEpisodeListTemplate }) {
        self.activeEpisodeListTemplate = nil
        self.activeDetailDrama = nil
        self.activeDetailEpisodes = []
        self.activeDetailPayload = nil
        self.activeDetailOfflineOnly = false
      }
      if !self.supportsVideoPlayback {
        self.onRequestSessionConfigurationRefresh?()
      }
    }
  }

  private func presentAlert(title: String, message: String) {
    guard let controller = interfaceController else { return }
    let ok = CPAlertAction(title: "知道了", style: .default) { [weak controller] _ in
      controller?.dismissTemplate(animated: true) { _, _ in }
    }
    let alert = CPAlertTemplate(titleVariants: [title, "\(title)：\(message)"], actions: [ok])
    if controller.presentedTemplate != nil {
      controller.dismissTemplate(animated: false) { _, _ in
        controller.presentTemplate(alert, animated: true) { _, _ in }
      }
    } else {
      controller.presentTemplate(alert, animated: true) { _, _ in }
    }
  }
}

private final class CarPlayDramaBox: NSObject {
  let item: CarPlayDramaItem
  init(_ item: CarPlayDramaItem) {
    self.item = item
  }
}
