import SwiftUI

private final class TVPiPWeakControllerRef {
    weak var controller: UIViewController?
}

public final class TVPiPRestoreHostingController: UIHostingController<TVPlayerView> {}

@MainActor
public enum TVPictureInPictureRestorePresenter {
    public static func present(
        session: TVPictureInPictureSession,
        from rootVC: UIViewController,
        canUseRootCover: Bool,
        onUseRootCover: () -> Void
    ) {
        if TVPictureInPictureCoordinator.shared.hasForegroundPresentation(forDramaId: session.drama.id) {
            return
        }
        var topVC = rootVC
        while let presented = topVC.presentedViewController {
            if presented is TVPiPRestoreHostingController {
                return
            }
            topVC = presented
        }

        if topVC === rootVC && canUseRootCover {
            onUseRootCover()
            return
        }

        let presentFrom: (UIViewController) -> Void = { hostVC in
            NSLog("🎯 [TVPiPRestorePresenter] 顶层控制器兜底恢复全屏播放器: drama='%@', episode=%d", session.drama.title, session.episodeIndex)
            let ref = TVPiPWeakControllerRef()
            let playerView = TVPlayerView(
                drama: session.drama,
                episodes: session.allEpisodes,
                initialEpisodeIndex: session.episodeIndex,
                initialPosition: session.currentPosition,
                onDismiss: {
                    ref.controller?.dismiss(animated: true)
                }
            )
            let controller = TVPiPRestoreHostingController(rootView: playerView)
            controller.modalPresentationStyle = .fullScreen
            ref.controller = controller
            hostVC.present(controller, animated: true)
        }

        if topVC.isBeingDismissed, let coordinator = topVC.transitionCoordinator {
            coordinator.animate(alongsideTransition: nil) { _ in
                var latest = rootVC
                while let next = latest.presentedViewController {
                    if next is TVPiPRestoreHostingController { return }
                    latest = next
                }
                presentFrom(latest)
            }
        } else {
            presentFrom(topVC)
        }
    }
}
