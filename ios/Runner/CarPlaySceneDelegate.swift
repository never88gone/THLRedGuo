import CarPlay
import UIKit

@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate, CPSessionConfigurationDelegate {
  private var sessionConfiguration: CPSessionConfiguration?
  private var sessionRefreshTask: Task<Void, Never>?
  private var carSessionObservers: [NSObjectProtocol] = []

  func templateApplicationScene(
    _ templateApplicationScene: CPTemplateApplicationScene,
    didConnect interfaceController: CPInterfaceController
  ) {
    THLAppLifecycleGuard.markEngineActive()
    (UIApplication.shared.delegate as? AppDelegate)?.ensureEngineReadyForCarPlay()
    let configuration = CPSessionConfiguration(delegate: self)
    sessionConfiguration = configuration
    installCarSessionObservers()
    CarPlayCoordinator.shared.onRequestSessionConfigurationRefresh = { [weak self] in
      self?.refreshSessionConfiguration(forceNotify: false)
    }
    CarPlayCoordinator.shared.connect(
      scene: templateApplicationScene,
      interfaceController: interfaceController,
      sessionConfiguration: configuration
    )
    scheduleSessionConfigurationProbeIfNeeded()
  }

  func templateApplicationScene(
    _ templateApplicationScene: CPTemplateApplicationScene,
    didDisconnectInterfaceController interfaceController: CPInterfaceController
  ) {
    sessionRefreshTask?.cancel()
    sessionRefreshTask = nil
    removeCarSessionObservers()
    CarPlayCoordinator.shared.onRequestSessionConfigurationRefresh = nil
    sessionConfiguration?.delegate = nil
    sessionConfiguration = nil
    CarPlayCoordinator.shared.disconnect(interfaceController: interfaceController)
    let hasRemainingScenes = UIApplication.shared.connectedScenes.contains {
      $0 !== templateApplicationScene && $0.activationState != .unattached
    }
    if !hasRemainingScenes {
      THLAppLifecycleGuard.markEngineStopping()
      (UIApplication.shared.delegate as? AppDelegate)?.handleSceneTeardown()
    }
  }

  func sessionConfiguration(
    _ sessionConfiguration: CPSessionConfiguration,
    limitedUserInterfacesChanged limitedUserInterfaces: CPLimitableUserInterface
  ) {
    refreshSessionConfiguration(forceNotify: true)
  }

  func sessionConfiguration(
    _ sessionConfiguration: CPSessionConfiguration,
    contentStyleChanged contentStyle: CPContentStyle
  ) {
    refreshSessionConfiguration(forceNotify: true)
  }

  private func installCarSessionObservers() {
    guard carSessionObservers.isEmpty else { return }
    let names = [
      Notification.Name("CARSessionVideoPlaybackAvailabilityChangedNotification"),
      Notification.Name("CARSessionDidConnectNotification"),
    ]
    for name in names {
      let observer = NotificationCenter.default.addObserver(
        forName: name,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        Task { @MainActor in
          self?.refreshSessionConfiguration(forceNotify: false)
        }
      }
      carSessionObservers.append(observer)
    }
  }

  private func removeCarSessionObservers() {
    for observer in carSessionObservers {
      NotificationCenter.default.removeObserver(observer)
    }
    carSessionObservers.removeAll()
  }

  private func scheduleSessionConfigurationProbeIfNeeded() {
    sessionRefreshTask?.cancel()
    if #available(iOS 26.4, *), sessionConfiguration?.supportsVideoPlayback == true {
      sessionRefreshTask = nil
      return
    }
    let delays: [UInt64] = [
      250_000_000,
      750_000_000,
      1_500_000_000,
      3_000_000_000,
      5_000_000_000,
    ]
    sessionRefreshTask = Task { @MainActor [weak self] in
      for delay in delays {
        try? await Task.sleep(nanoseconds: delay)
        guard !Task.isCancelled, let self else { return }
        self.refreshSessionConfiguration(forceNotify: false)
        if #available(iOS 26.4, *), self.sessionConfiguration?.supportsVideoPlayback == true {
          return
        }
      }
    }
  }

  private func refreshSessionConfiguration(forceNotify: Bool) {
    guard CarPlayCoordinator.shared.isConnected else { return }
    let previousSupportsVideo: Bool
    if #available(iOS 26.4, *) {
      previousSupportsVideo = sessionConfiguration?.supportsVideoPlayback ?? false
    } else {
      previousSupportsVideo = false
    }

    let probe = CPSessionConfiguration(delegate: CarPlaySessionProbeDelegate.shared)
    let latestSupportsVideo: Bool
    if #available(iOS 26.4, *) {
      latestSupportsVideo = probe.supportsVideoPlayback
    } else {
      latestSupportsVideo = false
    }

    if latestSupportsVideo != previousSupportsVideo {
      sessionConfiguration?.delegate = nil
      let fresh = CPSessionConfiguration(delegate: self)
      sessionConfiguration = fresh
      if #available(iOS 26.4, *), fresh.supportsVideoPlayback {
        sessionRefreshTask?.cancel()
        sessionRefreshTask = nil
      }
      CarPlayCoordinator.shared.handleSessionConfigurationChanged(fresh)
      return
    }

    if forceNotify, let current = sessionConfiguration {
      CarPlayCoordinator.shared.handleSessionConfigurationChanged(current)
    }
  }
}

private final class CarPlaySessionProbeDelegate: NSObject, CPSessionConfigurationDelegate {
  static let shared = CarPlaySessionProbeDelegate()
}
