import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    if ProcessInfo.processInfo.isiOSAppOnMac, let windowScene = scene as? UIWindowScene {
      windowScene.sizeRestrictions?.minimumSize = CGSize(width: 390, height: 600)
    }
  }

  override func sceneDidDisconnect(_ scene: UIScene) {
    let hasRemainingScenes = UIApplication.shared.connectedScenes.contains {
      $0 !== scene && $0.activationState != .unattached
    }
    if !hasRemainingScenes {
      THLAppLifecycleGuard.markEngineStopping()
      (UIApplication.shared.delegate as? AppDelegate)?.handleSceneTeardown()
    }
    super.sceneDidDisconnect(scene)
  }
}
