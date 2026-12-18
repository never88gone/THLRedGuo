import CarPlay
import UIKit

@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate, CPSessionConfigurationDelegate {
  private var sessionConfiguration: CPSessionConfiguration?

  func templateApplicationScene(
    _ templateApplicationScene: CPTemplateApplicationScene,
    didConnect interfaceController: CPInterfaceController
  ) {
    THLAppLifecycleGuard.markEngineActive()
    (UIApplication.shared.delegate as? AppDelegate)?.ensureEngineReadyForCarPlay()
    let configuration = CPSessionConfiguration(delegate: self)
    sessionConfiguration = configuration
    CarPlayCoordinator.shared.onRequestSessionConfigurationRefresh = { [weak self] in
      guard let self, let config = self.sessionConfiguration else { return }
      CarPlayCoordinator.shared.handleSessionConfigurationChanged(config)
    }
    CarPlayCoordinator.shared.connect(
      scene: templateApplicationScene,
      interfaceController: interfaceController,
      sessionConfiguration: configuration
    )
  }

  func templateApplicationScene(
    _ templateApplicationScene: CPTemplateApplicationScene,
    didDisconnectInterfaceController interfaceController: CPInterfaceController
  ) {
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
    CarPlayCoordinator.shared.handleSessionConfigurationChanged(sessionConfiguration)
  }

  func sessionConfiguration(
    _ sessionConfiguration: CPSessionConfiguration,
    contentStyleChanged contentStyle: CPContentStyle
  ) {
    CarPlayCoordinator.shared.handleSessionConfigurationChanged(sessionConfiguration)
  }
}
