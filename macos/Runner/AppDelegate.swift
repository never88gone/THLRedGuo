import Cocoa
import Darwin
import FlutterMacOS
import Security

@main
class AppDelegate: FlutterAppDelegate {
  private var icloudChannel: FlutterMethodChannel?
  private let bookmarkDefaultsKey = "thl_icloud_drive_bookmark_v1"
  private let folderNameDefaultsKey = "thl_icloud_drive_folder_name_v1"
  private var driveMonitorSource: DispatchSourceFileSystemObject?
  private var driveMonitorFD: Int32 = -1
  private var lastLocalDriveWrite = Date.distantPast
  private var kvsObserver: NSObjectProtocol?

  deinit {
    stopDriveMonitor()
    if let observer = kvsObserver {
      NotificationCenter.default.removeObserver(observer)
    }
  }

  private func hasICloudEntitlement() -> Bool {
    guard let task = SecTaskCreateFromSelf(nil) else {
      return false
    }
    let value = SecTaskCopyValueForEntitlement(
      task,
      "com.apple.developer.ubiquity-kvstore-identifier" as CFString,
      nil
    )
    return value != nil
  }

  private func resolveDriveFolderURL() -> URL? {
    guard let data = UserDefaults.standard.data(forKey: bookmarkDefaultsKey) else {
      return nil
    }
    var isStale = false
    do {
      let url = try URL(
        resolvingBookmarkData: data,
        options: [.withSecurityScope],
        relativeTo: nil,
        bookmarkDataIsStale: &isStale
      )
      if isStale, let fresh = try? url.bookmarkData(
        options: [.withSecurityScope],
        includingResourceValuesForKeys: nil,
        relativeTo: nil
      ) {
        UserDefaults.standard.set(fresh, forKey: bookmarkDefaultsKey)
      }
      var isDir: ObjCBool = false
      let accessed = url.startAccessingSecurityScopedResource()
      defer {
        if accessed {
          url.stopAccessingSecurityScopedResource()
        }
      }
      if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
        return url
      }
      return nil
    } catch {
      return nil
    }
  }

  private func realUserHomeDirectory() -> URL {
    if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
      return URL(fileURLWithPath: String(cString: dir), isDirectory: true)
    }
    return FileManager.default.homeDirectoryForCurrentUser
  }

  private func defaultICloudDriveDirectory() -> URL {
    let realHome = realUserHomeDirectory()
    let docs = realHome
      .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
    var isDir: ObjCBool = false
    if FileManager.default.fileExists(atPath: docs.path, isDirectory: &isDir), isDir.boolValue {
      return docs
    }
    let containerDocs = FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
    if FileManager.default.fileExists(atPath: containerDocs.path, isDirectory: &isDir), isDir.boolValue {
      return containerDocs
    }
    return docs
  }

  private func restoreLogicalURLIfPlaceholder(_ itemURL: URL) -> URL {
    let name = itemURL.lastPathComponent
    if name.hasPrefix("."), name.hasSuffix(".icloud"), name.count > 8 {
      let start = name.index(after: name.startIndex)
      let end = name.index(name.endIndex, offsetBy: -7)
      let logicalName = String(name[start..<end])
      if !logicalName.isEmpty {
        return itemURL.deletingLastPathComponent().appendingPathComponent(logicalName, isDirectory: false)
      }
    }
    return itemURL
  }

  private func buildCapabilities() -> [String: Any] {
    let entitled = hasICloudEntitlement()
    let signedIn = FileManager.default.ubiquityIdentityToken != nil
    let driveURL = resolveDriveFolderURL()
    let driveAuthorized = driveURL != nil
    let drivePath = driveURL?.path ?? UserDefaults.standard.string(forKey: folderNameDefaultsKey)

    let mode: String
    var reason: String? = nil
    if driveAuthorized {
      mode = "icloud_drive"
    } else if entitled {
      if signedIn {
        mode = "kvs"
      } else {
        mode = "unavailable"
        reason = "当前 Mac 尚未登录 Apple ID 或未启用 iCloud，请先在系统设置登录并开启 iCloud"
      }
    } else {
      mode = "needs_drive_folder"
      reason = signedIn
        ? "当前为独立发行版安装包，请授权一个 iCloud 云盘文件夹用于跨设备同步"
        : "未检测到已登录的 iCloud 账号或同步授权目录；请先在系统设置开启 iCloud 云盘并选择同步目录"
    }

    var info: [String: Any] = [
      "mode": mode,
      "entitled": entitled,
      "signedIn": signedIn,
      "driveAuthorized": driveAuthorized,
      "canPickDriveFolder": true,
    ]
    if let drivePath {
      info["drivePath"] = drivePath
    }
    if let reason {
      info["reason"] = reason
    }
    return info
  }

  private func startDriveMonitor(for folderURL: URL) {
    stopDriveMonitor()
    let accessed = folderURL.startAccessingSecurityScopedResource()
    let fd = open(folderURL.path, O_EVTONLY)
    if accessed {
      folderURL.stopAccessingSecurityScopedResource()
    }
    guard fd >= 0 else { return }
    driveMonitorFD = fd
    let source = DispatchSource.makeFileSystemObjectSource(
      fileDescriptor: fd,
      eventMask: [.write, .rename, .extend, .attrib],
      queue: .main
    )
    source.setEventHandler { [weak self] in
      guard let self else { return }
      if Date().timeIntervalSince(self.lastLocalDriveWrite) < 1.0 {
        return
      }
      self.icloudChannel?.invokeMethod("onICloudChanged", arguments: ["reason": 0])
    }
    source.setCancelHandler { [weak self] in
      if let currentFD = self?.driveMonitorFD, currentFD >= 0 {
        close(currentFD)
        self?.driveMonitorFD = -1
      }
    }
    driveMonitorSource = source
    source.resume()
  }

  private func stopDriveMonitor() {
    driveMonitorSource?.cancel()
    driveMonitorSource = nil
  }

  private func driveFileURL(folderURL: URL, key: String) -> URL {
    let safeKey = key.replacingOccurrences(of: "/", with: "_")
    return folderURL.appendingPathComponent("\(safeKey).json", isDirectory: false)
  }

  private func readDriveString(folderURL: URL, key: String) -> String? {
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
      let deadline = Date().addingTimeInterval(1.5)
      while !FileManager.default.fileExists(atPath: target.path), Date() < deadline {
        Thread.sleep(forTimeInterval: 0.1)
      }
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

  private func writeDriveString(folderURL: URL, key: String, value: String) -> Bool {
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
        self.lastLocalDriveWrite = Date()
        try data.write(to: url, options: [.atomic])
        ok = true
      } catch {
        ok = false
      }
    }
    return ok && writeError == nil
  }

  private func removeDriveString(folderURL: URL, key: String) -> Bool {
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

  override func applicationDidFinishLaunching(_ notification: Notification) {
    super.applicationDidFinishLaunching(notification)
    if let controller = mainFlutterWindow?.contentViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(name: "duanju/icloud", binaryMessenger: controller.engine.binaryMessenger)
      self.icloudChannel = channel
      let icloudEntitled = hasICloudEntitlement()

      if let existingDrive = resolveDriveFolderURL() {
        startDriveMonitor(for: existingDrive)
      }

      channel.setMethodCallHandler { [weak self] call, result in
        guard let self else {
          result(false)
          return
        }

        switch call.method {
        case "getCapabilities":
          result(self.buildCapabilities())
          return

        case "pickICloudDriveFolder":
          DispatchQueue.main.async {
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            panel.allowsMultipleSelection = false
            panel.title = "选择 iCloud 云盘同步文件夹"
            panel.message = "请选择或新建 iCloud 云盘中的文件夹（推荐在“iCloud 云盘”新建“糖葫芦Haw同步”）"
            panel.prompt = "授权同步目录"
            panel.directoryURL = self.defaultICloudDriveDirectory()

            let completion: (NSApplication.ModalResponse) -> Void = { response in
              guard response == .OK, let selectedURL = panel.url else {
                result(nil)
                return
              }
              do {
                let bookmark = try selectedURL.bookmarkData(
                  options: [.withSecurityScope],
                  includingResourceValuesForKeys: nil,
                  relativeTo: nil
                )
                UserDefaults.standard.set(bookmark, forKey: self.bookmarkDefaultsKey)
                UserDefaults.standard.set(selectedURL.path, forKey: self.folderNameDefaultsKey)
                self.startDriveMonitor(for: selectedURL)
                result(self.buildCapabilities())
              } catch {
                result(
                  FlutterError(
                    code: "ICLOUD_DRIVE_BOOKMARK_ERROR",
                    message: error.localizedDescription,
                    details: nil
                  )
                )
              }
            }

            if let window = self.mainFlutterWindow {
              panel.beginSheetModal(for: window, completionHandler: completion)
            } else {
              completion(panel.runModal())
            }
          }
          return

        case "clearICloudDriveFolder":
          self.stopDriveMonitor()
          UserDefaults.standard.removeObject(forKey: self.bookmarkDefaultsKey)
          UserDefaults.standard.removeObject(forKey: self.folderNameDefaultsKey)
          result(self.buildCapabilities())
          return

        default:
          break
        }

        if let driveURL = self.resolveDriveFolderURL() {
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
                let logicalURL = self.restoreLogicalURLIfPlaceholder(item)
                try? FileManager.default.startDownloadingUbiquitousItem(at: logicalURL)
              }
            }
            var isDir: ObjCBool = false
            result(FileManager.default.fileExists(atPath: driveURL.path, isDirectory: &isDir) && isDir.boolValue)
          case "getString":
            let args = call.arguments as? [String: Any]
            let key = args?["key"] as? String ?? ""
            result(self.readDriveString(folderURL: driveURL, key: key))
          case "setString":
            let args = call.arguments as? [String: Any]
            let key = args?["key"] as? String ?? ""
            let val = args?["value"] as? String ?? ""
            result(self.writeDriveString(folderURL: driveURL, key: key, value: val))
          case "remove":
            let args = call.arguments as? [String: Any]
            let key = args?["key"] as? String ?? ""
            result(self.removeDriveString(folderURL: driveURL, key: key))
          default:
            result(FlutterMethodNotImplemented)
          }
          return
        }

        guard icloudEntitled && FileManager.default.ubiquityIdentityToken != nil else {
          switch call.method {
          case "isAvailable", "synchronize":
            result(false)
          case "getString":
            result(nil)
          case "setString", "remove":
            result(false)
          default:
            result(FlutterMethodNotImplemented)
          }
          return
        }

        let kv = NSUbiquitousKeyValueStore.default
        switch call.method {
        case "isAvailable":
          result(true)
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

      if icloudEntitled {
        self.kvsObserver = NotificationCenter.default.addObserver(
          forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
          object: nil,
          queue: .main
        ) { [weak self] notification in
          let reason = notification.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
          self?.icloudChannel?.invokeMethod("onICloudChanged", arguments: ["reason": reason ?? 0])
        }
        NSUbiquitousKeyValueStore.default.synchronize()
      }
    }
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}

