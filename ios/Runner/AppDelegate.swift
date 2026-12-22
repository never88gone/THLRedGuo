import Flutter
import UIKit
import CFNetwork
import AVKit
import AVFoundation
import CoreMedia
import CarPlay
import MediaPlayer
import UniformTypeIdentifiers
import WebKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, AVPictureInPictureControllerDelegate, UIDocumentPickerDelegate {
  private let encryptedMediaStream = EncryptedMediaStream()
  private let airPlayCastBridge = AirPlayCastBridge()
  private var pipController: AVPictureInPictureController?
  private var pipPlayer: AVPlayer?
  private var pipPlayerLayer: AVPlayerLayer?
  private var pipContainerView: UIView?
  private var diagnosticsExportPending = false
  private var deviceChannel: FlutterMethodChannel?
  private var carPlayChannel: FlutterMethodChannel?
  private var icloudChannel: FlutterMethodChannel?
  private var backgroundAudioChannel: FlutterMethodChannel?
  private var backgroundAudioCommandsRegistered = false
  private var backgroundAudioCommandTokens: [(MPRemoteCommand, Any)] = []
  private var backgroundAudioPolicyEnabled = false
  private var backgroundAudioActive = false
  private var backgroundLifecycleObservers: [NSObjectProtocol] = []
  private struct DetachedBackgroundPlayerLayer {
    weak var layer: AVPlayerLayer?
    weak var player: AVPlayer?
  }
  private var detachedBackgroundPlayerLayers: [DetachedBackgroundPlayerLayer] = []
  private var headlessCarPlayEngine: FlutterEngine?
  private var hasMainImplicitEngine = false
  private var pipObservation: NSKeyValueObservation?
  private var pipItemStatusObservation: NSKeyValueObservation?
  private var pipReadyForDisplayObservation: NSKeyValueObservation?
  private var pipTimeoutWorkItem: DispatchWorkItem?
  private var pipCheckTimer: Timer?
  private var currentPipDramaId: String?
  private var currentPipEpisodeIndex: Int = 0
  private var currentPipMetadata: [String: Any]?
  private var pipEndObserver: NSObjectProtocol?
  private var pipReplaceStatusObservation: NSKeyValueObservation?
  private var icloudObserver: NSObjectProtocol?
  private var terminateObserver: NSObjectProtocol?
  private var pendingICloudFolderResult: FlutterResult?
  private var pendingVideoExportResult: FlutterResult?
  private weak var activeVideoExportPicker: UIDocumentPickerViewController?
  private let icloudBookmarkDefaultsKey = "thl_icloud_drive_bookmark_v1"
  private let icloudFolderNameDefaultsKey = "thl_icloud_drive_folder_name_v1"
  private var pipSessionId: UInt64 = 0
  private var pipBackgroundTask: UIBackgroundTaskIdentifier = .invalid

  deinit {
    if let observer = icloudObserver {
      NotificationCenter.default.removeObserver(observer)
    }
    if let observer = terminateObserver {
      NotificationCenter.default.removeObserver(observer)
    }
    for observer in backgroundLifecycleObservers {
      NotificationCenter.default.removeObserver(observer)
    }
    backgroundLifecycleObservers.removeAll()
  }

  func handleSceneTeardown() {
    THLAppLifecycleGuard.markEngineStopping()
    THLMpvLifecycleGuard.shutdownAllHandles()
    let tearDownMain = { [weak self] in
      self?.backgroundAudioPolicyEnabled = false
      self?.backgroundAudioActive = false
      self?.detachedBackgroundPlayerLayers.removeAll()
      self?.cleanUpPip()
      self?.airPlayCastBridge.stop()
      self?.headlessCarPlayEngine?.destroyContext()
      self?.headlessCarPlayEngine = nil
      MainActor.assumeIsolated {
        CarPlayCoordinator.shared.stopPlayback(reportFinalProgress: false)
      }
    }
    if Thread.isMainThread {
      tearDownMain()
    } else {
      DispatchQueue.main.async(execute: tearDownMain)
    }
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    THLAppLifecycleGuard.markEngineActive()
    if terminateObserver == nil {
      terminateObserver = NotificationCenter.default.addObserver(
        forName: Notification.Name("NSApplicationWillTerminateNotification"),
        object: nil,
        queue: .main
      ) { [weak self] _ in
        self?.handleSceneTeardown()
      }
    }
    installBackgroundAudioLifecycleObservers()
    do {
      try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
      try AVAudioSession.sharedInstance().setActive(true)
    } catch {}
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func applicationWillTerminate(_ application: UIApplication) {
    handleSceneTeardown()
    super.applicationWillTerminate(application)
  }

  override func application(
    _ application: UIApplication,
    supportedInterfaceOrientationsFor window: UIWindow?
  ) -> UIInterfaceOrientationMask {
    return .all
  }

  override func application(
    _ application: UIApplication,
    configurationForConnecting connectingSceneSession: UISceneSession,
    options: UIScene.ConnectionOptions
  ) -> UISceneConfiguration {
    if connectingSceneSession.role == .carTemplateApplication {
      let config = UISceneConfiguration(
        name: "CarPlay",
        sessionRole: connectingSceneSession.role
      )
      config.sceneClass = CPTemplateApplicationScene.self
      config.delegateClass = CarPlaySceneDelegate.self
      return config
    }
    if connectingSceneSession.role == .windowApplication {
      return UISceneConfiguration(
        name: "flutter",
        sessionRole: connectingSceneSession.role
      )
    }
    return UISceneConfiguration(
      name: nil,
      sessionRole: connectingSceneSession.role
    )
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    THLAppLifecycleGuard.markEngineActive()
    hasMainImplicitEngine = true
    if let headless = headlessCarPlayEngine {
      headlessCarPlayEngine = nil
      headless.destroyContext()
    }
    registerEnginePluginsAndChannels(with: engineBridge.pluginRegistry)
  }

  func ensureEngineReadyForCarPlay() {
    guard !hasMainImplicitEngine, headlessCarPlayEngine == nil else { return }
    THLAppLifecycleGuard.markEngineActive()
    let engine = FlutterEngine(
      name: "thl_carplay_headless",
      project: nil,
      allowHeadlessExecution: true
    )
    if engine.run() {
      headlessCarPlayEngine = engine
      registerEnginePluginsAndChannels(with: engine)
    }
  }

  private func registerEnginePluginsAndChannels(with targetPluginRegistry: FlutterPluginRegistry) {
    let registry = SafePluginRegistry(
      target: targetPluginRegistry,
      disabledLifecyclePlugins: ["FlutterForegroundTaskPlugin"]
    )
    GeneratedPluginRegistrant.register(with: registry)
    if let registrar = registry.registrar(forPlugin: "CarPlayBridge") {
      let carPlayChannel = FlutterMethodChannel(
        name: "duanju/carplay",
        binaryMessenger: registrar.messenger()
      )
      self.carPlayChannel = carPlayChannel
      if Thread.isMainThread {
        MainActor.assumeIsolated {
          CarPlayCoordinator.shared.bind(channel: carPlayChannel)
        }
      } else {
        DispatchQueue.main.async {
          MainActor.assumeIsolated {
            CarPlayCoordinator.shared.bind(channel: carPlayChannel)
          }
        }
      }
    }
    if let registrar = registry.registrar(forPlugin: "EncryptedMediaStream") {
      let channel = FlutterMethodChannel(name: "duanju/encrypted_stream", binaryMessenger: registrar.messenger())
      channel.setMethodCallHandler { [weak self] call, result in
        self?.encryptedMediaStream.handle(call, result: result)
      }
    }
    if let registrar = registry.registrar(forPlugin: "AirPlayCastBridge") {
      let airPlayChannel = FlutterMethodChannel(name: "duanju/airplay_cast", binaryMessenger: registrar.messenger())
      self.airPlayCastBridge.bind(channel: airPlayChannel)
      airPlayChannel.setMethodCallHandler { [weak self] call, result in
        self?.airPlayCastBridge.handle(call, result: result)
      }
    }
    if let registrar = registry.registrar(forPlugin: "DeviceSettings") {
      let channel = FlutterMethodChannel(name: "duanju/device", binaryMessenger: registrar.messenger())
      self.deviceChannel = channel
      channel.setMethodCallHandler { [weak self] call, result in
        guard let self = self else { return }
        if call.method == "hongguoPlaybackProfileMetadata" || call.method == "hongguoPlaybackProfileRuntime" {
          do {
            if call.method == "hongguoPlaybackProfileRuntime", let profile = try HongguoPlaybackProfileVault.load() {
              result(["configuration": profile.configuration, "sdkVersion": profile.sdkVersion, "appVersion": profile.appVersion])
            } else {
              result(try HongguoPlaybackProfileVault.metadata())
            }
          } catch HongguoProfileStorageError.invalidProfile {
            result(FlutterError(code: "LOCAL_PROFILE_INVALID", message: HongguoProfileStorageError.invalidProfile.localizedDescription, details: nil))
          } catch {
            result(FlutterError(code: "LOCAL_PROFILE_UNAVAILABLE", message: error.localizedDescription, details: nil))
          }
          return
        }
        if call.method == "importHongguoPlaybackApk" {
          guard let arguments = call.arguments as? [String: Any], let path = arguments["path"] as? String, path.hasPrefix("/") else {
            result(FlutterError(code: "INVALID_APK_FILE", message: "请选择本机的红果官方 APK", details: nil))
            return
          }
          Task {
            do {
              let profile = try await Task.detached(priority: .userInitiated) {
                let url = URL(fileURLWithPath: path)
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                return try HongguoApkImporter(url: url).extract()
              }.value
              try HongguoPlaybackProfileVault.save(profile)
              let metadata = try HongguoPlaybackProfileVault.metadata()
              await MainActor.run {
                result(metadata)
              }
            } catch {
              await MainActor.run {
                result(FlutterError(code: "APK_IMPORT_FAILED", message: error.localizedDescription, details: nil))
              }
            }
          }
          return
        }
        if call.method == "removeHongguoPlaybackProfile" {
          do {
            try HongguoPlaybackProfileVault.remove()
            result(["imported": false])
          } catch {
            result(FlutterError(code: "LOCAL_PROFILE_UNAVAILABLE", message: error.localizedDescription, details: nil))
          }
          return
        }
        if call.method == "exportDiagnostics" {
          self.exportDiagnostics(call.arguments, result: result)
          return
        }
        if call.method == "exportVideoFilesToFilesApp" {
          self.exportVideoFilesToFilesApp(call.arguments, result: result)
          return
        }
        if call.method == "availableStorageBytes" {
          let args = call.arguments as? [String: Any]
          let rawPath = args?["path"] as? String
          let targetPath = (rawPath != nil && !rawPath!.isEmpty) ? rawPath! : NSHomeDirectory()
          let url = URL(fileURLWithPath: targetPath)
          let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
          if let bytes = values?.volumeAvailableCapacityForImportantUsage {
            result(bytes)
          } else if let bytes = values?.volumeAvailableCapacity {
            result(Int64(bytes))
          } else {
            result(nil)
          }
          return
        }
        if call.method == "cacheStats" {
          let cache = URLCache.shared
          result(["bytes": Int64(cache.currentDiskUsage + cache.currentMemoryUsage)])
          return
        }
        if call.method == "clearNativeCache" {
          let cache = URLCache.shared
          let freed = Int64(cache.currentDiskUsage + cache.currentMemoryUsage)
          cache.removeAllCachedResponses()
          CarPlayCoverLoader.shared.clearCache()
          let types: Set<String> = [
            WKWebsiteDataTypeDiskCache,
            WKWebsiteDataTypeMemoryCache,
          ]
          let store = WKWebsiteDataStore.default()
          store.fetchDataRecords(ofTypes: types) { records in
            store.removeData(ofTypes: types, for: records) {
              result(["freedBytes": freed])
            }
          }
          return
        }
        if call.method == "isPad" {
          result(UIDevice.current.userInterfaceIdiom == .pad)
          return
        }
        if call.method == "deviceInfo" {
          result([
            "television": false,
            "isPad": UIDevice.current.userInterfaceIdiom == .pad,
            "isMacOSHosted": ProcessInfo.processInfo.isiOSAppOnMac,
            "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
          ])
          return
        }
        if call.method == "pictureInPictureStatus" {
          self.ensureAudioSessionConfigured()
          let supported = AVPictureInPictureController.isPictureInPictureSupported()
          let active = self.pipController?.isPictureInPictureActive ?? false
          result([
            "supported": supported,
            "active": active
          ])
          return
        }
        if call.method == "enterPictureInPicture" {
          self.ensureAudioSessionConfigured()
          let supported = AVPictureInPictureController.isPictureInPictureSupported()
          guard supported else {
            result(["supported": false, "active": false, "requested": false, "error": "当前设备或系统未支持画中画功能"])
            return
          }
          let args = call.arguments as? [String: Any]
          let urlStr = args?["url"] as? String ?? ""
          let headers = args?["headers"] as? [String: String] ?? [:]
          let positionMs = args?["position"] as? Int ?? 0
          let speed = (args?["speed"] as? NSNumber)?.floatValue ?? 1.0

          self.currentPipDramaId = args?["dramaId"] as? String
          self.currentPipEpisodeIndex = args?["episodeIndex"] as? Int ?? 0
          self.currentPipMetadata = args?["detail"] as? [String: Any]

          let sourceX = (args?["x"] as? NSNumber)?.doubleValue
          let sourceY = (args?["y"] as? NSNumber)?.doubleValue
          let sourceW = (args?["width"] as? NSNumber)?.doubleValue
          let sourceH = (args?["height"] as? NSNumber)?.doubleValue
          var sourceRect: CGRect? = nil
          if let x = sourceX, let y = sourceY, let w = sourceW, let h = sourceH, w > 0, h > 0 {
            sourceRect = CGRect(x: x, y: y, width: w, height: h)
          }

          let targetUrl = self.parseMediaUrl(urlStr)

          if let url = targetUrl {
            self.startPip(with: url, headers: headers, positionMs: positionMs, speed: speed, sourceRect: sourceRect, result: result)
          } else if let controller = self.pipController, controller.isPictureInPicturePossible {
            controller.startPictureInPicture()
            result(["supported": true, "active": false, "requested": true])
          } else {
            result([
              "supported": true,
              "active": false,
              "requested": false,
              "error": urlStr.isEmpty ? "未找到当前播放的视频地址" : "视频地址解析失败，请检查播放状态"
            ])
          }
          return
        }
        if call.method == "replacePictureInPictureItem" {
          let args = call.arguments as? [String: Any]
          let urlStr = args?["url"] as? String ?? ""
          let headers = args?["headers"] as? [String: String] ?? [:]
          let episodeIndex = args?["episodeIndex"] as? Int ?? self.currentPipEpisodeIndex
          let speed = (args?["speed"] as? NSNumber)?.floatValue ?? 1.0
          guard let url = self.parseMediaUrl(urlStr) else {
            result(["replaced": false, "error": "视频地址解析失败"])
            return
          }
          self.replacePipItem(with: url, headers: headers, episodeIndex: episodeIndex, speed: speed, result: result)
          return
        }
        if call.method == "stopPictureInPicture" {
          let positionMs = self.currentPipPositionMs()
          self.pipController?.stopPictureInPicture()
          self.cleanUpPip()
          result(["stopped": true, "position": positionMs])
          return
        }
        if call.method == "registerMpvHandle" {
          let args = call.arguments as? [String: Any]
          let handle = (args?["handle"] as? NSNumber)?.int64Value ?? 0
          THLMpvLifecycleGuard.registerHandle(handle)
          result(handle > 0)
          return
        }
        if call.method == "unregisterMpvHandle" {
          let args = call.arguments as? [String: Any]
          let handle = (args?["handle"] as? NSNumber)?.int64Value ?? 0
          THLMpvLifecycleGuard.unregisterHandle(handle)
          result(true)
          return
        }
        guard call.method == "systemProxy" else {
          result(FlutterMethodNotImplemented)
          return
        }
        let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] ?? [:]
        func address(_ prefix: String) -> String {
          guard (settings["\(prefix)Enable"] as? NSNumber)?.boolValue == true,
                let host = settings["\(prefix)Proxy"] as? String,
                let port = settings["\(prefix)Port"] as? NSNumber,
                !host.isEmpty, port.intValue > 0 else { return "" }
          let name = host.contains(":") ? "[\(host)]" : host
          return "http://\(name):\(port.intValue)"
        }
        let http = address("HTTP")
        let https = address("HTTPS")
        result(["http": http, "https": https.isEmpty ? http : https,
                "bypass": settings["ExceptionsList"] as? [String] ?? [],
                "pac": (settings["ProxyAutoConfigEnable"] as? NSNumber)?.boolValue == true])
      }
    }

    if let registrar = registry.registrar(forPlugin: "BackgroundAudio") {
      let bgChannel = FlutterMethodChannel(name: "duanju/background_audio", binaryMessenger: registrar.messenger())
      self.backgroundAudioChannel = bgChannel
      bgChannel.setMethodCallHandler { [weak self] call, result in
        guard let self = self else {
          result(nil)
          return
        }
        let args = call.arguments as? [String: Any]
        switch call.method {
        case "setPolicy":
          let enabled = args?["enabled"] as? Bool ?? false
          self.backgroundAudioPolicyEnabled = enabled
          if enabled {
            self.ensureAudioSessionConfigured()
            if UIApplication.shared.applicationState == .background {
              self.detachActivePlayerLayersForBackgroundAudio()
            }
          } else if !self.backgroundAudioActive {
            self.restoreDetachedPlayerLayersIfNeeded()
          }
          result(nil)
        case "start", "update":
          self.backgroundAudioActive = true
          self.ensureAudioSessionConfigured()
          self.registerBackgroundAudioRemoteCommands()
          let title = args?["title"] as? String ?? "糖葫芦Haw"
          let episode = args?["episode"] as? String ?? ""
          let playing = args?["playing"] as? Bool ?? false
          var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [String: Any]()
          info[MPMediaItemPropertyTitle] = episode.isEmpty ? title : "\(title) · \(episode)"
          info[MPMediaItemPropertyArtist] = "糖葫芦Haw 后台听剧"
          info[MPNowPlayingInfoPropertyDefaultPlaybackRate] = 1.0
          info[MPNowPlayingInfoPropertyPlaybackRate] = playing ? 1.0 : 0.0
          if let durationMs = (args?["durationMs"] as? NSNumber)?.doubleValue, durationMs > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = durationMs / 1000.0
          }
          if let positionMs = (args?["positionMs"] as? NSNumber)?.doubleValue, positionMs >= 0 {
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = positionMs / 1000.0
          }
          MPNowPlayingInfoCenter.default().nowPlayingInfo = info
          if #available(iOS 13.0, *) {
            MPNowPlayingInfoCenter.default().playbackState = playing ? .playing : .paused
          }
          if UIApplication.shared.applicationState == .background {
            self.detachActivePlayerLayersForBackgroundAudio()
          }
          result(nil)
        case "stop":
          self.backgroundAudioActive = false
          if args?["clearPolicy"] as? Bool == true {
            self.backgroundAudioPolicyEnabled = false
          }
          if !self.backgroundAudioPolicyEnabled {
            self.restoreDetachedPlayerLayersIfNeeded()
          }
          MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
          if #available(iOS 13.0, *) {
            MPNowPlayingInfoCenter.default().playbackState = .stopped
          }
          self.unregisterBackgroundAudioRemoteCommands()
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }

    if let registrar = registry.registrar(forPlugin: "ICloudSync") {
      let icloudChannel = FlutterMethodChannel(name: "duanju/icloud", binaryMessenger: registrar.messenger())
      self.icloudChannel = icloudChannel
      icloudChannel.setMethodCallHandler { [weak self] call, result in
        guard let self else {
          result(false)
          return
        }

        switch call.method {
        case "getCapabilities":
          result(self.buildICloudCapabilities())
          return

        case "pickICloudDriveFolder":
          DispatchQueue.main.async {
            self.presentICloudFolderPicker(result: result)
          }
          return

        case "clearICloudDriveFolder":
          UserDefaults.standard.removeObject(forKey: self.icloudBookmarkDefaultsKey)
          UserDefaults.standard.removeObject(forKey: self.icloudFolderNameDefaultsKey)
          result(self.buildICloudCapabilities())
          return

        default:
          break
        }

        if let driveURL = self.resolveICloudDriveFolderURL() {
          switch call.method {
          case "isAvailable":
            result(true)
          case "synchronize":
            let accessed = driveURL.startAccessingSecurityScopedResource()
            defer {
              if accessed {
                driveURL.stopAccessingSecurityScopedResource()
              }
            }
            if let files = try? FileManager.default.contentsOfDirectory(
              at: driveURL,
              includingPropertiesForKeys: nil,
              options: []
            ) {
              for item in files where item.lastPathComponent.hasSuffix(".icloud") {
                try? FileManager.default.startDownloadingUbiquitousItem(at: item)
              }
            }
            var isDir: ObjCBool = false
            result(FileManager.default.fileExists(atPath: driveURL.path, isDirectory: &isDir) && isDir.boolValue)
          case "getString":
            let args = call.arguments as? [String: Any]
            let key = args?["key"] as? String ?? ""
            result(self.readICloudDriveString(folderURL: driveURL, key: key))
          case "setString":
            let args = call.arguments as? [String: Any]
            let key = args?["key"] as? String ?? ""
            let val = args?["value"] as? String ?? ""
            result(self.writeICloudDriveString(folderURL: driveURL, key: key, value: val))
          case "remove":
            let args = call.arguments as? [String: Any]
            let key = args?["key"] as? String ?? ""
            result(self.removeICloudDriveString(folderURL: driveURL, key: key))
          default:
            result(FlutterMethodNotImplemented)
          }
          return
        }

        let kv = NSUbiquitousKeyValueStore.default
        switch call.method {
        case "isAvailable":
          result(FileManager.default.ubiquityIdentityToken != nil)
        case "getString":
          let args = call.arguments as? [String: Any]
          let key = args?["key"] as? String ?? ""
          result(kv.string(forKey: key))
        case "setString":
          let args = call.arguments as? [String: Any]
          let key = args?["key"] as? String ?? ""
          let val = args?["value"] as? String ?? ""
          kv.set(val, forKey: key)
          result(true)
        case "remove":
          let args = call.arguments as? [String: Any]
          let key = args?["key"] as? String ?? ""
          kv.removeObject(forKey: key)
          result(true)
        case "synchronize":
          result(kv.synchronize())
        default:
          result(FlutterMethodNotImplemented)
        }
      }

      if let oldObserver = self.icloudObserver {
        NotificationCenter.default.removeObserver(oldObserver)
        self.icloudObserver = nil
      }
      self.icloudObserver = NotificationCenter.default.addObserver(
        forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
        object: nil,
        queue: .main
      ) { [weak self] notification in
        let reason = notification.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
        self?.icloudChannel?.invokeMethod("onICloudChanged", arguments: ["reason": reason ?? 0])
      }
    }
  }

  private func ensureAudioSessionConfigured() {
    do {
      let audioSession = AVAudioSession.sharedInstance()
      try audioSession.setCategory(.playback, mode: .moviePlayback, options: [])
      try audioSession.setActive(true)
    } catch {
      NSLog("[PiP] ensureAudioSessionConfigured failed: %@", error.localizedDescription)
    }
  }

  private func installBackgroundAudioLifecycleObservers() {
    guard backgroundLifecycleObservers.isEmpty else { return }
    let didEnterBg = NotificationCenter.default.addObserver(
      forName: UIApplication.didEnterBackgroundNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      guard let self else { return }
      guard self.backgroundAudioPolicyEnabled || self.backgroundAudioActive else { return }
      guard self.pipController?.isPictureInPictureActive != true else { return }
      self.ensureAudioSessionConfigured()
      self.detachActivePlayerLayersForBackgroundAudio()
    }
    let willEnterFg = NotificationCenter.default.addObserver(
      forName: UIApplication.willEnterForegroundNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.restoreDetachedPlayerLayersIfNeeded()
    }
    let didBecomeActive = NotificationCenter.default.addObserver(
      forName: UIApplication.didBecomeActiveNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.restoreDetachedPlayerLayersIfNeeded()
    }
    backgroundLifecycleObservers = [didEnterBg, willEnterFg, didBecomeActive]
  }

  private func flutterViewControllers() -> [FlutterViewController] {
    var controllers: [FlutterViewController] = []
    for scene in UIApplication.shared.connectedScenes {
      guard let windowScene = scene as? UIWindowScene else { continue }
      for window in windowScene.windows {
        collectFlutterViewControllers(from: window.rootViewController, into: &controllers)
      }
    }
    return controllers
  }

  private func collectFlutterViewControllers(
    from controller: UIViewController?,
    into output: inout [FlutterViewController]
  ) {
    guard let controller else { return }
    if let flutterVC = controller as? FlutterViewController {
      output.append(flutterVC)
    }
    for child in controller.children {
      collectFlutterViewControllers(from: child, into: &output)
    }
    if let presented = controller.presentedViewController {
      collectFlutterViewControllers(from: presented, into: &output)
    }
  }

  private func detachActivePlayerLayersForBackgroundAudio() {
    guard pipController?.isPictureInPictureActive != true else { return }
    var activeCarPlay = false
    if Thread.isMainThread {
      activeCarPlay = MainActor.assumeIsolated { CarPlayCoordinator.shared.isActivelyPlayingOrLoaded }
    }
    if activeCarPlay { return }
    for flutterVC in flutterViewControllers() {
      guard let sublayers = flutterVC.view.layer.sublayers else { continue }
      for sublayer in sublayers {
        guard let playerLayer = sublayer as? AVPlayerLayer else { continue }
        if playerLayer === pipPlayerLayer { continue }
        guard let avPlayer = playerLayer.player else { continue }
        avPlayer.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        let alreadyTracked = detachedBackgroundPlayerLayers.contains { $0.layer === playerLayer }
        if !alreadyTracked {
          detachedBackgroundPlayerLayers.append(
            DetachedBackgroundPlayerLayer(layer: playerLayer, player: avPlayer)
          )
        }
        playerLayer.player = nil
      }
    }
  }

  private func restoreDetachedPlayerLayersIfNeeded() {
    guard !detachedBackgroundPlayerLayers.isEmpty else { return }
    for entry in detachedBackgroundPlayerLayers {
      guard let layer = entry.layer, let avPlayer = entry.player else { continue }
      if layer.player == nil {
        layer.player = avPlayer
      }
    }
    detachedBackgroundPlayerLayers.removeAll()
  }

  private func registerBackgroundAudioRemoteCommands() {
    guard !backgroundAudioCommandsRegistered else { return }
    backgroundAudioCommandsRegistered = true
    DispatchQueue.main.async {
      UIApplication.shared.beginReceivingRemoteControlEvents()
    }
    let center = MPRemoteCommandCenter.shared()
    center.playCommand.isEnabled = true
    center.pauseCommand.isEnabled = true
    center.togglePlayPauseCommand.isEnabled = true
    center.previousTrackCommand.isEnabled = true
    center.nextTrackCommand.isEnabled = true

    let isCarPlayActive: () -> Bool = {
      if Thread.isMainThread {
        return MainActor.assumeIsolated { CarPlayCoordinator.shared.isActivelyPlayingOrLoaded }
      }
      return false
    }

    let t1 = center.playCommand.addTarget { [weak self] _ in
      if isCarPlayActive() { return .noActionableNowPlayingItem }
      self?.backgroundAudioChannel?.invokeMethod("remoteAction", arguments: ["action": "play"])
      return .success
    }
    let t2 = center.pauseCommand.addTarget { [weak self] _ in
      if isCarPlayActive() { return .noActionableNowPlayingItem }
      self?.backgroundAudioChannel?.invokeMethod("remoteAction", arguments: ["action": "pause"])
      return .success
    }
    let t3 = center.togglePlayPauseCommand.addTarget { [weak self] _ in
      if isCarPlayActive() { return .noActionableNowPlayingItem }
      self?.backgroundAudioChannel?.invokeMethod("remoteAction", arguments: ["action": "toggle"])
      return .success
    }
    let t4 = center.previousTrackCommand.addTarget { [weak self] _ in
      if isCarPlayActive() { return .noActionableNowPlayingItem }
      self?.backgroundAudioChannel?.invokeMethod("remoteAction", arguments: ["action": "prev"])
      return .success
    }
    let t5 = center.nextTrackCommand.addTarget { [weak self] _ in
      if isCarPlayActive() { return .noActionableNowPlayingItem }
      self?.backgroundAudioChannel?.invokeMethod("remoteAction", arguments: ["action": "next"])
      return .success
    }
    backgroundAudioCommandTokens = [
      (center.playCommand, t1),
      (center.pauseCommand, t2),
      (center.togglePlayPauseCommand, t3),
      (center.previousTrackCommand, t4),
      (center.nextTrackCommand, t5),
    ]
  }

  private func unregisterBackgroundAudioRemoteCommands() {
    guard backgroundAudioCommandsRegistered else { return }
    backgroundAudioCommandsRegistered = false
    for (cmd, token) in backgroundAudioCommandTokens {
      cmd.removeTarget(token)
    }
    backgroundAudioCommandTokens.removeAll()
  }

  private func parseMediaUrl(_ urlStr: String) -> URL? {
    let clean = urlStr.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !clean.isEmpty else { return nil }
    if clean.hasPrefix("file://") {
      let path = String(clean.dropFirst(7))
      return URL(fileURLWithPath: path)
    }
    if clean.hasPrefix("/") {
      return URL(fileURLWithPath: clean)
    }
    if let direct = URL(string: clean) {
      return direct
    }
    if let encoded = clean.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
       let parsed = URL(string: encoded) {
      return parsed
    }
    let fixed = clean
      .replacingOccurrences(of: "|", with: "%7C")
      .replacingOccurrences(of: " ", with: "%20")
      .replacingOccurrences(of: "^", with: "%5E")
      .replacingOccurrences(of: "`", with: "%60")
      .replacingOccurrences(of: "{", with: "%7B")
      .replacingOccurrences(of: "}", with: "%7D")
    return URL(string: fixed)
  }

  private func exportDiagnostics(_ arguments: Any?, result: @escaping FlutterResult) {
    guard !diagnosticsExportPending else {
      result(FlutterError(code: "EXPORT_BUSY", message: "日志导出窗口已打开", details: nil))
      return
    }
    guard let values = arguments as? [String: Any],
          let report = values["report"] as? String,
          !report.isEmpty, report.utf8.count <= 512 * 1024,
          var presenter = activeRootViewController else {
      result(FlutterError(code: "INVALID_REPORT", message: "诊断报告为空或无法打开导出窗口", details: nil))
      return
    }
    while let presented = presenter.presentedViewController, !presented.isBeingDismissed {
      presenter = presented
    }
    guard !presenter.isBeingDismissed, presenter.view.window != nil else {
      result(FlutterError(code: "EXPORT_UNAVAILABLE", message: "请返回应用后重新导出日志", details: nil))
      return
    }
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("THL-diagnostics-" + UUID().uuidString, isDirectory: true)
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      let file = directory.appendingPathComponent("THL-diagnostics.txt")
      try report.write(to: file, atomically: true, encoding: .utf8)
      let activity = UIActivityViewController(activityItems: [file], applicationActivities: nil)
      if let popover = activity.popoverPresentationController {
        popover.sourceView = presenter.view
        popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
        popover.permittedArrowDirections = []
      }
      diagnosticsExportPending = true
      var replySent = false
      let replyOnce: (Any?) -> Void = { payload in
        if Thread.isMainThread {
          guard !replySent else { return }
          replySent = true
          result(payload)
        } else {
          DispatchQueue.main.async {
            guard !replySent else { return }
            replySent = true
            result(payload)
          }
        }
      }
      activity.completionWithItemsHandler = { [weak self] _, completed, _, error in
        DispatchQueue.main.async {
          self?.diagnosticsExportPending = false
          try? FileManager.default.removeItem(at: directory)
          if error != nil {
            replyOnce(FlutterError(code: "EXPORT_FAILED", message: "日志导出未完成，请重试", details: nil))
          } else {
            replyOnce(["completed": completed])
          }
        }
      }
      presenter.present(activity, animated: true)
    } catch {
      diagnosticsExportPending = false
      try? FileManager.default.removeItem(at: directory)
      result(FlutterError(code: "EXPORT_FAILED", message: "无法生成诊断日志文件", details: nil))
    }
  }

  private var activeRootViewController: UIViewController? {
    if let root = self.window?.rootViewController {
      return root
    }
    if #available(iOS 13.0, *) {
      for scene in UIApplication.shared.connectedScenes {
        if let windowScene = scene as? UIWindowScene {
          for window in windowScene.windows where window.isKeyWindow || window.rootViewController != nil {
            if let root = window.rootViewController {
              return root
            }
          }
        }
      }
    }
    return UIApplication.shared.keyWindow?.rootViewController
  }

  private func logPip(_ message: String) {
    NSLog("[PiP-Native] %@", message)
    DispatchQueue.main.async { [weak self] in
      self?.deviceChannel?.invokeMethod("pipLog", arguments: message)
    }
  }

  private func currentPipPositionMs() -> Int {
    guard let seconds = pipPlayer?.currentTime().seconds,
          seconds.isFinite,
          seconds >= 0 else {
      return 0
    }
    return Int(min(seconds * 1000.0, Double(Int.max)))
  }

  private func cleanUpPip() {
    if !Thread.isMainThread {
      DispatchQueue.main.async { [weak self] in
        self?.cleanUpPip()
      }
      return
    }
    self.pipSessionId &+= 1
    self.pipTimeoutWorkItem?.cancel()
    self.pipTimeoutWorkItem = nil
    self.pipCheckTimer?.invalidate()
    self.pipCheckTimer = nil
    self.pipObservation?.invalidate()
    self.pipObservation = nil
    self.pipReadyForDisplayObservation?.invalidate()
    self.pipReadyForDisplayObservation = nil
    self.pipItemStatusObservation?.invalidate()
    self.pipItemStatusObservation = nil
    self.pipReplaceStatusObservation?.invalidate()
    self.pipReplaceStatusObservation = nil
    if let observer = self.pipEndObserver {
      NotificationCenter.default.removeObserver(observer)
      self.pipEndObserver = nil
    }
    self.pipPlayer?.pause()
    self.pipPlayer?.replaceCurrentItem(with: nil)
    self.pipPlayer = nil
    self.pipPlayerLayer?.removeFromSuperlayer()
    self.pipPlayerLayer = nil
    self.pipContainerView?.removeFromSuperview()
    self.pipContainerView = nil
    self.pipController?.delegate = nil
    self.pipController = nil
    self.endPipBackgroundTask()
  }

  private func beginPipBackgroundTask() {
    guard pipBackgroundTask == .invalid else { return }
    pipBackgroundTask = UIApplication.shared.beginBackgroundTask(withName: "THLAutoPipStart") { [weak self] in
      self?.endPipBackgroundTask()
    }
  }

  private func endPipBackgroundTask() {
    let taskId = pipBackgroundTask
    guard taskId != .invalid else { return }
    pipBackgroundTask = .invalid
    UIApplication.shared.endBackgroundTask(taskId)
  }

  private func observePipItemEnd(_ item: AVPlayerItem) {
    if let observer = self.pipEndObserver {
      NotificationCenter.default.removeObserver(observer)
    }
    self.pipEndObserver = NotificationCenter.default.addObserver(
      forName: .AVPlayerItemDidPlayToEndTime,
      object: item,
      queue: .main
    ) { [weak self] _ in
      guard let self = self, self.pipController?.isPictureInPictureActive ?? false else { return }
      self.logPip("PiP item reached end: episode=\(self.currentPipEpisodeIndex)")
      self.deviceChannel?.invokeMethod("pictureInPictureEnded", arguments: [
        "episodeIndex": self.currentPipEpisodeIndex
      ])
    }
  }

  private func replacePipItem(
    with url: URL,
    headers: [String: String],
    episodeIndex: Int,
    speed: Float,
    result: @escaping FlutterResult
  ) {
    guard let player = self.pipPlayer, self.pipController?.isPictureInPictureActive ?? false else {
      result(["replaced": false, "error": "画中画已关闭"])
      return
    }
    logPip("replacePipItem: episode=\(episodeIndex), url=\(url.absoluteString)")
    var assetOptions: [String: Any] = [:]
    if !url.isFileURL && !headers.isEmpty {
      assetOptions["AVURLAssetHTTPHeaderFieldsKey"] = headers
    }
    let item = AVPlayerItem(asset: AVURLAsset(url: url, options: assetOptions))
    self.pipReplaceStatusObservation?.invalidate()
    self.pipReplaceStatusObservation = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
      DispatchQueue.main.async {
        guard let self = self else { return }
        switch observed.status {
        case .readyToPlay:
          self.pipReplaceStatusObservation?.invalidate()
          self.pipReplaceStatusObservation = nil
          self.pipPlayer?.playImmediately(atRate: speed)
        case .failed:
          self.pipReplaceStatusObservation?.invalidate()
          self.pipReplaceStatusObservation = nil
          let message = observed.error?.localizedDescription ?? "视频加载异常"
          self.logPip("replacePipItem failed: \(message)")
          self.deviceChannel?.invokeMethod("pictureInPictureItemFailed", arguments: [
            "episodeIndex": episodeIndex,
            "error": message
          ])
        default:
          break
        }
      }
    }
    self.currentPipEpisodeIndex = episodeIndex
    self.observePipItemEnd(item)
    player.replaceCurrentItem(with: item)
    player.playImmediately(atRate: speed)
    result(["replaced": true])
  }

  private func startPip(
    with url: URL,
    headers: [String: String],
    positionMs: Int,
    speed: Float,
    sourceRect: CGRect?,
    result: @escaping FlutterResult
  ) {
    logPip("startPip: url=\(url.absoluteString), pos=\(positionMs), speed=\(speed), sourceRect=\(String(describing: sourceRect))")
    ensureAudioSessionConfigured()
    self.cleanUpPip()
    self.beginPipBackgroundTask()
    let sessionId = self.pipSessionId

    var assetOptions: [String: Any] = [:]
    if !url.isFileURL && !headers.isEmpty {
      assetOptions["AVURLAssetHTTPHeaderFieldsKey"] = headers
    }
    let asset = AVURLAsset(url: url, options: assetOptions)
    let playerItem = AVPlayerItem(asset: asset)
    let player = AVPlayer(playerItem: playerItem)
    player.actionAtItemEnd = .none
    if #available(iOS 16.0, *) {
      player.preventsDisplaySleepDuringVideoPlayback = true
    }
    self.pipPlayer = player
    self.observePipItemEnd(playerItem)

    guard let rootVC = self.activeRootViewController else {
      self.cleanUpPip()
      result([
        "supported": true,
        "active": false,
        "requested": false,
        "error": "无法获取应用窗口视图，请在界面显示后重试"
      ])
      return
    }

    let targetBounds = sourceRect ?? rootVC.view.bounds

    let view = UIView(frame: targetBounds)
    view.backgroundColor = .black
    view.alpha = 0
    view.isUserInteractionEnabled = false
    rootVC.view.addSubview(view)
    self.pipContainerView = view

    let layer = AVPlayerLayer(player: player)
    layer.frame = view.bounds
    layer.videoGravity = .resizeAspect
    view.layer.addSublayer(layer)
    self.pipPlayerLayer = layer

    guard AVPictureInPictureController.isPictureInPictureSupported() else {
      self.cleanUpPip()
      result([
        "supported": false,
        "active": false,
        "requested": false,
        "error": "当前设备或系统暂不支持画中画功能"
      ])
      return
    }

    let controller = AVPictureInPictureController(playerLayer: layer)
    self.pipController = controller
    controller?.delegate = self
    if #available(iOS 14.2, *) {
      controller?.canStartPictureInPictureAutomaticallyFromInline = true
    }

    var hasStartedPip = false
    let attemptStartPip: () -> Void = { [weak self] in
      guard let self = self, self.pipSessionId == sessionId, !hasStartedPip else { return }
      guard let pipCtrl = self.pipController else { return }

      let isPossible = pipCtrl.isPictureInPicturePossible
      let isReady = self.pipPlayerLayer?.isReadyForDisplay ?? false
      self.logPip("attemptStartPip check: isPossible=\(isPossible), isReadyForDisplay=\(isReady)")

      guard isPossible && isReady else {
        return
      }

      hasStartedPip = true
      self.logPip("Calling pipCtrl.startPictureInPicture() with layer ready!")
      self.pipCheckTimer?.invalidate()
      self.pipCheckTimer = nil
      self.pipObservation?.invalidate()
      self.pipObservation = nil
      self.pipReadyForDisplayObservation?.invalidate()
      self.pipReadyForDisplayObservation = nil

      self.pipContainerView?.alpha = 1.0
      self.ensureAudioSessionConfigured()
      pipCtrl.startPictureInPicture()
    }

    self.pipItemStatusObservation = playerItem.observe(\.status, options: [.new, .initial]) { [weak self] item, _ in
      DispatchQueue.main.async {
        guard let self = self, self.pipSessionId == sessionId else { return }
        switch item.status {
        case .readyToPlay:
          self.pipItemStatusObservation?.invalidate()
          self.pipItemStatusObservation = nil

          var hasTriggeredPlay = false
          let beginPlayAndObserve = { [weak self] in
            guard let self = self, self.pipSessionId == sessionId, !hasTriggeredPlay else { return }
            hasTriggeredPlay = true
            self.logPip("beginPlayAndObserve: start playing and observing")
            self.pipPlayer?.playImmediately(atRate: speed)

            self.pipReadyForDisplayObservation = self.pipPlayerLayer?.observe(\.isReadyForDisplay, options: [.new, .initial]) { _, _ in
              DispatchQueue.main.async {
                attemptStartPip()
              }
            }

            self.pipObservation = self.pipController?.observe(\.isPictureInPicturePossible, options: [.new, .initial]) { _, _ in
              DispatchQueue.main.async {
                attemptStartPip()
              }
            }

            self.pipCheckTimer?.invalidate()
            self.pipCheckTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] timer in
              guard let self = self, self.pipSessionId == sessionId else {
                timer.invalidate()
                return
              }
              if hasStartedPip || (self.pipController?.isPictureInPictureActive ?? false) {
                timer.invalidate()
              } else {
                attemptStartPip()
              }
            }
          }

          if positionMs > 0 {
            let seekTime = CMTime(value: CMTimeValue(positionMs), timescale: 1000)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
              beginPlayAndObserve()
            }
            let tolerance = CMTime(value: 500, timescale: 1000)
            player.seek(to: seekTime, toleranceBefore: tolerance, toleranceAfter: tolerance) { _ in
              DispatchQueue.main.async {
                beginPlayAndObserve()
              }
            }
          } else {
            beginPlayAndObserve()
          }
        case .failed:
          self.pipItemStatusObservation?.invalidate()
          self.pipItemStatusObservation = nil
          let errorMsg = item.error?.localizedDescription ?? "视频加载异常"
          self.logPip("AVPlayerItem failed: \(errorMsg)")
          self.cleanUpPip()
          self.deviceChannel?.invokeMethod("pictureInPictureChanged", arguments: [
            "active": false,
            "error": "画中画视频加载失败: \(errorMsg)"
          ])
        case .unknown:
          break
        @unknown default:
          break
        }
      }
    }

    let timeoutItem = DispatchWorkItem { [weak self] in
      guard let self = self, self.pipSessionId == sessionId else { return }
      if !(self.pipController?.isPictureInPictureActive ?? false) {
        self.logPip("Start PiP timeout (8s)")
        self.cleanUpPip()
        self.deviceChannel?.invokeMethod("pictureInPictureChanged", arguments: [
          "active": false,
          "error": "启动画中画未就绪，请检查网络或系统画中画设置"
        ])
      }
    }
    self.pipTimeoutWorkItem = timeoutItem
    DispatchQueue.main.asyncAfter(deadline: .now() + 8.0, execute: timeoutItem)

    result(["supported": true, "active": false, "requested": true])
  }

  func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
    guard pictureInPictureController === self.pipController else { return }
    logPip("didStartPictureInPicture triggered successfully!")
    self.pipTimeoutWorkItem?.cancel()
    self.pipTimeoutWorkItem = nil
    self.pipCheckTimer?.invalidate()
    self.pipCheckTimer = nil
    self.pipObservation?.invalidate()
    self.pipObservation = nil
    self.pipReadyForDisplayObservation?.invalidate()
    self.pipReadyForDisplayObservation = nil
    self.pipContainerView?.isHidden = true
    self.endPipBackgroundTask()
    deviceChannel?.invokeMethod("pictureInPictureChanged", arguments: ["active": true])
  }

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
  ) {
    guard pictureInPictureController === self.pipController else {
      completionHandler(false)
      return
    }
    let positionMs = currentPipPositionMs()
    logPip("restoreUserInterfaceForPictureInPictureStopWithCompletionHandler: pos=\(positionMs)")
    var args: [String: Any] = [
      "position": positionMs,
      "episodeIndex": self.currentPipEpisodeIndex
    ]
    if let dramaId = self.currentPipDramaId {
      args["dramaId"] = dramaId
    }
    if let metadata = self.currentPipMetadata {
      args["detail"] = metadata
    }
    var completed = false
    let completeOnce: (Bool) -> Void = { value in
      if Thread.isMainThread {
        guard !completed else { return }
        completed = true
        completionHandler(value)
      } else {
        DispatchQueue.main.async {
          guard !completed else { return }
          completed = true
          completionHandler(value)
        }
      }
    }
    guard !THLAppLifecycleGuard.isEngineStopping(), let channel = deviceChannel else {
      completeOnce(true)
      return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
      completeOnce(true)
    }
    channel.invokeMethod("restorePictureInPictureUI", arguments: args, result: { _ in
      completeOnce(true)
    })
  }

  func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
    guard pictureInPictureController === self.pipController else { return }
    let positionMs = currentPipPositionMs()
    logPip("didStopPictureInPicture at pos=\(positionMs)")
    deviceChannel?.invokeMethod("pictureInPictureChanged", arguments: ["active": false, "position": positionMs])
    cleanUpPip()
    self.currentPipDramaId = nil
    self.currentPipMetadata = nil
  }

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    failedToStartPictureInPictureWithError error: Error
  ) {
    guard pictureInPictureController === self.pipController else { return }
    let err = error as NSError
    logPip("failedToStartPictureInPictureWithError: domain=\(err.domain), code=\(err.code), desc=\(err.localizedDescription), userInfo=\(err.userInfo)")
    self.pipTimeoutWorkItem?.cancel()
    self.pipTimeoutWorkItem = nil
    self.cleanUpPip()
    deviceChannel?.invokeMethod("pictureInPictureChanged", arguments: ["active": false, "error": error.localizedDescription])
  }

  private func resolveICloudDriveFolderURL() -> URL? {
    guard let data = UserDefaults.standard.data(forKey: icloudBookmarkDefaultsKey) else {
      return nil
    }
    var isStale = false
    do {
      let url = try URL(
        resolvingBookmarkData: data,
        options: [],
        relativeTo: nil,
        bookmarkDataIsStale: &isStale
      )
      if isStale, let fresh = try? url.bookmarkData(
        options: [],
        includingResourceValuesForKeys: nil,
        relativeTo: nil
      ) {
        UserDefaults.standard.set(fresh, forKey: icloudBookmarkDefaultsKey)
      }
      let accessed = url.startAccessingSecurityScopedResource()
      defer {
        if accessed {
          url.stopAccessingSecurityScopedResource()
        }
      }
      var isDir: ObjCBool = false
      if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
        return url
      }
      return nil
    } catch {
      return nil
    }
  }

  private func buildICloudCapabilities() -> [String: Any] {
    let signedIn = FileManager.default.ubiquityIdentityToken != nil
    let driveURL = resolveICloudDriveFolderURL()
    let driveAuthorized = driveURL != nil
    let drivePath = driveURL?.lastPathComponent ?? UserDefaults.standard.string(forKey: icloudFolderNameDefaultsKey)
    let mode = driveAuthorized ? "icloud_drive" : (signedIn ? "kvs" : "unavailable")
    var info: [String: Any] = [
      "mode": mode,
      "entitled": true,
      "signedIn": signedIn,
      "driveAuthorized": driveAuthorized,
      "canPickDriveFolder": true,
    ]
    if let drivePath {
      info["drivePath"] = drivePath
    }
    if mode == "unavailable" {
      info["reason"] = "当前设备未登录 Apple ID 或未开启 iCloud"
    }
    return info
  }

  private func topViewControllerForPicker() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let root = scenes.flatMap { $0.windows }.first(where: { $0.isKeyWindow })?.rootViewController
      ?? scenes.flatMap { $0.windows }.first?.rootViewController
    var current = root
    while let presented = current?.presentedViewController {
      current = presented
    }
    return current
  }

  private func exportVideoFilesToFilesApp(_ arguments: Any?, result: @escaping FlutterResult) {
    guard pendingVideoExportResult == nil else {
      result(FlutterError(code: "EXPORT_BUSY", message: "文件导出选择器已打开", details: nil))
      return
    }
    guard let values = arguments as? [String: Any],
          let rawPaths = values["paths"] as? [String],
          !rawPaths.isEmpty else {
      result(FlutterError(code: "INVALID_PATHS", message: "没有可导出的视频文件", details: nil))
      return
    }
    let fileURLs: [URL] = rawPaths.compactMap { raw in
      let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty, FileManager.default.fileExists(atPath: trimmed) else { return nil }
      return URL(fileURLWithPath: trimmed)
    }
    guard !fileURLs.isEmpty else {
      result(FlutterError(code: "FILES_NOT_FOUND", message: "待导出的临时视频文件不存在", details: nil))
      return
    }
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      guard let presenter = self.topViewControllerForPicker(),
            !presenter.isBeingDismissed,
            presenter.view.window != nil else {
        result(FlutterError(code: "PICKER_UNAVAILABLE", message: "当前页面无法打开系统“文件”选择器", details: nil))
        return
      }
      let picker = UIDocumentPickerViewController(forExporting: fileURLs, asCopy: true)
      picker.delegate = self
      picker.shouldShowFileExtensions = true
      self.activeVideoExportPicker = picker
      self.pendingVideoExportResult = result
      presenter.present(picker, animated: true)
    }
  }

  private func presentICloudFolderPicker(result: @escaping FlutterResult) {
    guard let presenter = topViewControllerForPicker() else {
      result(nil)
      return
    }
    pendingICloudFolderResult?(nil)
    pendingICloudFolderResult = result
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
    picker.delegate = self
    picker.allowsMultipleSelection = false
    presenter.present(picker, animated: true)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    if controller === activeVideoExportPicker || (pendingVideoExportResult != nil && pendingICloudFolderResult == nil) {
      let callback = pendingVideoExportResult
      pendingVideoExportResult = nil
      activeVideoExportPicker = nil
      callback?(["saved": false, "cancelled": true])
      return
    }
    let callback = pendingICloudFolderResult
    pendingICloudFolderResult = nil
    callback?(nil)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    if controller === activeVideoExportPicker || (pendingVideoExportResult != nil && pendingICloudFolderResult == nil) {
      let callback = pendingVideoExportResult
      pendingVideoExportResult = nil
      activeVideoExportPicker = nil
      callback?([
        "saved": true,
        "cancelled": false,
        "count": urls.count,
        "paths": urls.map { $0.path }
      ])
      return
    }
    let callback = pendingICloudFolderResult
    pendingICloudFolderResult = nil
    guard let url = urls.first else {
      callback?(nil)
      return
    }
    let accessed = url.startAccessingSecurityScopedResource()
    defer {
      if accessed {
        url.stopAccessingSecurityScopedResource()
      }
    }
    do {
      let bookmark = try url.bookmarkData(
        options: [],
        includingResourceValuesForKeys: nil,
        relativeTo: nil
      )
      UserDefaults.standard.set(bookmark, forKey: icloudBookmarkDefaultsKey)
      UserDefaults.standard.set(url.lastPathComponent, forKey: icloudFolderNameDefaultsKey)
      callback?(buildICloudCapabilities())
    } catch {
      callback?(
        FlutterError(
          code: "ICLOUD_DRIVE_BOOKMARK_ERROR",
          message: error.localizedDescription,
          details: nil
        )
      )
    }
  }

  private func driveFileURL(folderURL: URL, key: String) -> URL {
    let safeKey = key.replacingOccurrences(of: "/", with: "_")
    return folderURL.appendingPathComponent("\(safeKey).json", isDirectory: false)
  }

  private func readICloudDriveString(folderURL: URL, key: String) -> String? {
    let accessed = folderURL.startAccessingSecurityScopedResource()
    defer {
      if accessed {
        folderURL.stopAccessingSecurityScopedResource()
      }
    }
    let target = driveFileURL(folderURL: folderURL, key: key)
    let placeholder = folderURL.appendingPathComponent(".\(target.lastPathComponent).icloud")
    if !FileManager.default.fileExists(atPath: target.path),
       FileManager.default.fileExists(atPath: placeholder.path) {
      try? FileManager.default.startDownloadingUbiquitousItem(at: target)
    }
    var readError: NSError?
    var result: String?
    let coordinator = NSFileCoordinator(filePresenter: nil)
    coordinator.coordinate(readingItemAt: target, options: [], error: &readError) { url in
      if let data = try? Data(contentsOf: url) {
        result = String(data: data, encoding: .utf8)
      }
    }
    return result
  }

  private func writeICloudDriveString(folderURL: URL, key: String, value: String) -> Bool {
    let accessed = folderURL.startAccessingSecurityScopedResource()
    defer {
      if accessed {
        folderURL.stopAccessingSecurityScopedResource()
      }
    }
    let target = driveFileURL(folderURL: folderURL, key: key)
    guard let data = value.data(using: .utf8) else { return false }
    var writeError: NSError?
    var ok = false
    let coordinator = NSFileCoordinator(filePresenter: nil)
    coordinator.coordinate(writingItemAt: target, options: .forReplacing, error: &writeError) { url in
      do {
        try data.write(to: url, options: [.atomic])
        ok = true
      } catch {
        ok = false
      }
    }
    return ok && writeError == nil
  }

  private func removeICloudDriveString(folderURL: URL, key: String) -> Bool {
    let accessed = folderURL.startAccessingSecurityScopedResource()
    defer {
      if accessed {
        folderURL.stopAccessingSecurityScopedResource()
      }
    }
    let target = driveFileURL(folderURL: folderURL, key: key)
    guard FileManager.default.fileExists(atPath: target.path) else {
      return true
    }
    var deleteError: NSError?
    var ok = false
    let coordinator = NSFileCoordinator(filePresenter: nil)
    coordinator.coordinate(writingItemAt: target, options: .forDeleting, error: &deleteError) { url in
      do {
        try FileManager.default.removeItem(at: url)
        ok = true
      } catch {
        ok = false
      }
    }
    return ok && deleteError == nil
  }
}
