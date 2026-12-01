import XCTest
import AVKit
import SwiftUI
@testable import THLRedLook

@MainActor
final class TVPictureInPictureTests: XCTestCase {
    private var coordinator: TVPictureInPictureCoordinator!

    override func setUp() async throws {
        try await super.setUp()
        coordinator = TVPictureInPictureCoordinator.shared
    }

    func testCoordinatorInitialState() {
        XCTAssertNotNil(coordinator)
        XCTAssertEqual(coordinator.isPictureInPictureActive, false)
        XCTAssertEqual(coordinator.isStartingPiP, false)
        XCTAssertEqual(coordinator.shouldRestoreFullScreen, false)
    }

    func testSessionRegistrationAndUpdateProgress() {
        let drama = Drama(
            id: "pip_test_drama_01",
            source: "hongguo",
            title: "画中画测试短剧",
            description: "画中画功能测试简介",
            cover: "https://example.com/cover.jpg",
            episodes: 20
        )
        let episodes = (1...20).map { Episode(id: "ep_\($0)", title: "第 \($0) 集", number: $0) }
        let player = AVPlayer()

        let playerLayer = AVPlayerLayer(player: player)
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            return
        }
        let controller = AVPictureInPictureController(playerLayer: playerLayer)!

        coordinator.register(
            controller: controller,
            player: player,
            drama: drama,
            currentEpisodeIndex: 3,
            allEpisodes: episodes,
            initialPosition: 15.0
        )

        XCTAssertNotNil(coordinator.currentSession)
        XCTAssertEqual(coordinator.currentSession?.drama.id, "pip_test_drama_01")
        XCTAssertEqual(coordinator.currentSession?.episodeIndex, 3)
        XCTAssertEqual(coordinator.currentSession?.currentPosition, 15.0)

        // 测试进度更新
        coordinator.updatePlaybackProgress(position: 45.0)
        XCTAssertEqual(coordinator.currentSession?.currentPosition, 45.0)

        // 测试注销
        coordinator.unregister(controller: controller)
        XCTAssertNil(coordinator.activeController)
        XCTAssertNil(coordinator.currentSession)
    }

    func testPictureInPictureLifecycleCallbacks() {
        let drama = Drama(
            id: "pip_test_drama_02",
            source: "hongguo",
            title: "画中画生命周期测试",
            description: "生命周期回调验证",
            cover: "https://example.com/cover.jpg",
            episodes: 10
        )
        let episodes = (1...10).map { Episode(id: "ep_\($0)", title: "第 \($0) 集", number: $0) }
        let player = AVPlayer()
        let playerLayer = AVPlayerLayer(player: player)
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
        let controller = AVPictureInPictureController(playerLayer: playerLayer)!

        coordinator.register(
            controller: controller,
            player: player,
            drama: drama,
            currentEpisodeIndex: 1,
            allEpisodes: episodes,
            initialPosition: 0
        )

        // 模拟即将启动
        coordinator.pictureInPictureControllerWillStartPictureInPicture(controller)
        XCTAssertTrue(coordinator.isStartingPiP)
        XCTAssertFalse(coordinator.isPictureInPictureActive)

        // 模拟成功启动
        coordinator.pictureInPictureControllerDidStartPictureInPicture(controller)
        XCTAssertFalse(coordinator.isStartingPiP)
        XCTAssertTrue(coordinator.isPictureInPictureActive)

        // 模拟全屏恢复请求
        var restoredSuccess: Bool? = nil
        coordinator.pictureInPictureController(controller) { success in
            restoredSuccess = success
        }
        XCTAssertTrue(coordinator.shouldRestoreFullScreen)

        // 调用完成全屏恢复
        coordinator.completeRestore(success: true)
        XCTAssertEqual(restoredSuccess, true)
        XCTAssertFalse(coordinator.shouldRestoreFullScreen)

        // 模拟画中画停止
        coordinator.pictureInPictureControllerDidStopPictureInPicture(controller)
        XCTAssertFalse(coordinator.isPictureInPictureActive)
    }

    func testRestoreHandledMechanism() {
        let player = AVPlayer()
        let playerLayer = AVPlayerLayer(player: player)
        guard AVPictureInPictureController.isPictureInPictureSupported(),
              let controller = AVPictureInPictureController(playerLayer: playerLayer) else {
            coordinator.shouldRestoreFullScreen = true
            coordinator.markRestoreHandled()
            XCTAssertFalse(coordinator.shouldRestoreFullScreen)
            return
        }

        coordinator.pictureInPictureController(controller) { _ in }
        XCTAssertTrue(coordinator.shouldRestoreFullScreen)

        coordinator.markRestoreHandled()
        XCTAssertFalse(coordinator.shouldRestoreFullScreen)
    }

    func testPiPContinuousPlaybackNextEpisode() async {
        let drama = Drama(
            id: "pip_test_drama_03",
            source: "hongguo",
            title: "画中画连播测试",
            description: "连续播放验证",
            cover: "https://example.com/cover.jpg",
            episodes: 5
        )
        let episodes = (1...5).map { Episode(id: "ep_\($0)", title: "第 \($0) 集", number: $0) }
        let player = AVPlayer()
        let playerLayer = AVPlayerLayer(player: player)
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
        let controller = AVPictureInPictureController(playerLayer: playerLayer)!

        coordinator.register(
            controller: controller,
            player: player,
            drama: drama,
            currentEpisodeIndex: 2,
            allEpisodes: episodes,
            initialPosition: 100.0
        )

        // 验证切集前
        XCTAssertEqual(coordinator.currentSession?.episodeIndex, 2)

        // 触发画中画连续切集
        await coordinator.playNextEpisodeInPiP()

        // 验证当前集数已切到第 3 集，播放进度复位为 0
        XCTAssertEqual(coordinator.currentSession?.episodeIndex, 3)
        XCTAssertEqual(coordinator.currentSession?.currentPosition, 0)
    }

    func testRestoreFromPiPPreservesActivePlayerItemWithoutBlackScreen() throws {
        let item = AVPlayerItem(url: URL(string: "https://example.com/pip_restore.mp4")!)
        let player = AVPlayer(playerItem: item)
        let hostView = TVGlobalPiPHostUIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        coordinator.bindGlobalHost(view: hostView)

        let drama = Drama(id: "pip_restore_drama", source: "hongguo", title: "恢复不黑屏测试", episodes: 3)
        let episodes = [Episode(id: "1", title: "第1集", number: 1)]
        let layer = AVPlayerLayer(player: player)
        guard AVPictureInPictureController.isPictureInPictureSupported(),
              let controller = AVPictureInPictureController(playerLayer: layer) else {
            return
        }

        coordinator.register(
            controller: controller,
            player: player,
            drama: drama,
            currentEpisodeIndex: 1,
            allEpisodes: episodes,
            initialPosition: 10.0
        )
        hostView.attachPlayer(player)
        coordinator.pictureInPictureControllerWillStartPictureInPicture(controller)
        coordinator.pictureInPictureControllerDidStartPictureInPicture(controller)

        // 模拟用户从画中画点恢复全屏
        var restoredHandlerCalled = false
        coordinator.pictureInPictureController(controller) { success in
            restoredHandlerCalled = success
        }
        XCTAssertTrue(coordinator.isRestoring)
        XCTAssertTrue(coordinator.hasRestoreCompletionHandler)

        // PlayerViewModel.onAppear 调用 checkRestorePiP 并随后调用 completeRestore(success: true)
        let playerPiP = PlayerPiPCoordinator()
        let restored = try XCTUnwrap(playerPiP.checkRestorePiP(dramaId: drama.id))
        XCTAssertTrue(restored.player === player)
        coordinator.completeRestore(success: true)
        XCTAssertTrue(restoredHandlerCalled)
        XCTAssertTrue(coordinator.isRestoring, "completeRestore 在 didStop 回调前不得过早清除 isRestoring")

        // 系统随后异步结束画中画回调 didStopPictureInPicture：必须解绑后台宿主图层，但绝不能置空 currentItem
        coordinator.pictureInPictureControllerDidStopPictureInPicture(controller)
        XCTAssertFalse(coordinator.isRestoring)
        XCTAssertFalse(coordinator.isPictureInPictureActive)
        XCTAssertNil(hostView.playerLayer.player, "退出画中画后后台1x1宿主图层必须解绑")
        XCTAssertNotNil(player.currentItem, "恢复全屏绝不能清空原 AVPlayer 的 currentItem 导致黑屏")
    }

    func testStartingDifferentVideoStopsCompetingPiPToPreventDualPlayback() {
        let item = AVPlayerItem(url: URL(string: "https://example.com/pip_competing.mp4")!)
        let player = AVPlayer(playerItem: item)
        let hostView = TVGlobalPiPHostUIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        coordinator.bindGlobalHost(view: hostView)

        let dramaA = Drama(id: "pip_drama_a", source: "hongguo", title: "剧A", episodes: 2)
        let layer = AVPlayerLayer(player: player)
        guard AVPictureInPictureController.isPictureInPictureSupported(),
              let controller = AVPictureInPictureController(playerLayer: layer) else {
            return
        }

        coordinator.register(
            controller: controller,
            player: player,
            drama: dramaA,
            currentEpisodeIndex: 1,
            allEpisodes: [Episode(id: "1", title: "第1集", number: 1)],
            initialPosition: 5.0
        )
        hostView.attachPlayer(player)
        coordinator.pictureInPictureControllerWillStartPictureInPicture(controller)
        coordinator.pictureInPictureControllerDidStartPictureInPicture(controller)
        XCTAssertTrue(coordinator.isPictureInPictureActive)

        // 用户切换到另一部剧 B 播放时，必须立即停掉剧 A 的小窗播放器，避免两个视频同时播放
        let playerPiP = PlayerPiPCoordinator()
        playerPiP.stopCompetingPiPIfNeeded(forDramaId: "pip_drama_b")
        XCTAssertFalse(coordinator.isPictureInPictureActive)
        XCTAssertNil(coordinator.activePlayer)
        XCTAssertNil(hostView.playerLayer.player)
        XCTAssertNil(player.currentItem)
    }

    func testFailedRestoreCleansUpAndPreventsDualAudioOnReentry() {
        let oldItem = AVPlayerItem(url: URL(string: "https://example.com/pip_old.mp4")!)
        let oldPlayer = AVPlayer(playerItem: oldItem)
        let hostView = TVGlobalPiPHostUIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        coordinator.bindGlobalHost(view: hostView)

        let drama = Drama(id: "pip_dual_audio_drama", source: "hongguo", title: "防双声测试短剧", episodes: 5)
        let episodes = (1...5).map { Episode(id: "ep_\($0)", title: "第\($0)集", number: $0) }

        coordinator.register(
            player: oldPlayer,
            drama: drama,
            currentEpisodeIndex: 1,
            allEpisodes: episodes,
            initialPosition: 12.0
        )
        hostView.attachPlayer(oldPlayer)
        coordinator.simulatePiPActiveForTesting()

        // 1. 模拟点击画中画恢复请求后页面未能弹出，导致 isRestoring == true 但未转移到前台
        var completionResult: Bool?
        coordinator.simulateRestoreRequestForTesting { success in
            completionResult = success
        }
        XCTAssertTrue(coordinator.isRestoring)
        XCTAssertFalse(coordinator.hasTransferredPlayerToForeground)

        // 若随后用户自己从外层重新打开新播放器（即使同剧），必须强行停掉旧画中画，绝不能放行导致两个声音
        let newItem = AVPlayerItem(url: URL(string: "https://example.com/pip_new.mp4")!)
        let newPlayer = AVPlayer(playerItem: newItem)
        coordinator.stopIfActiveForDifferentPlayback(dramaId: drama.id, episodeIndex: 1, activePlayerCandidate: nil)
        coordinator.registerActiveAudioPlayer(newPlayer)

        XCTAssertEqual(completionResult, false)
        XCTAssertFalse(coordinator.isPictureInPictureActive)
        XCTAssertFalse(coordinator.isRestoring)
        XCTAssertNil(oldPlayer.currentItem, "未转移到前台的旧画中画播放器必须被清空，杜绝两个声音")
        XCTAssertNotNil(newPlayer.currentItem)

        // 2. 再次验证：若恢复卡住且系统直接回调 didStop（未经过 foreground transfer），同样必须暂停清空旧播放器
        let thirdItem = AVPlayerItem(url: URL(string: "https://example.com/pip_third.mp4")!)
        let thirdPlayer = AVPlayer(playerItem: thirdItem)
        coordinator.registerActiveAudioPlayer(thirdPlayer)
        coordinator.register(
            player: thirdPlayer,
            drama: drama,
            currentEpisodeIndex: 2,
            allEpisodes: episodes,
            initialPosition: 0
        )
        coordinator.simulatePiPActiveForTesting()

        var secondCompletionResult: Bool?
        coordinator.simulateRestoreRequestForTesting { success in
            secondCompletionResult = success
        }
        coordinator.simulatePiPDidStopForTesting()

        XCTAssertEqual(secondCompletionResult, false)
        XCTAssertFalse(coordinator.isRestoring)
        XCTAssertFalse(coordinator.hasTransferredPlayerToForeground)
        XCTAssertNil(thirdPlayer.currentItem, "恢复失败后系统停止画中画必须暂停清理旧播放器")
        XCTAssertNil(newPlayer.currentItem, "注册新活跃播放器时上一台活跃播放器也必须被清空")
    }

    func testOpeningDifferentEpisodeStopsActivePiPInsteadOfHijacking() {
        let oldItem = AVPlayerItem(url: URL(string: "https://example.com/pip_ep1.mp4")!)
        let oldPlayer = AVPlayer(playerItem: oldItem)
        let hostView = TVGlobalPiPHostUIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        coordinator.bindGlobalHost(view: hostView)

        let drama = Drama(id: "pip_episode_switch", source: "hongguo", title: "同剧切集防双声", episodes: 5)
        let episodes = (1...5).map { Episode(id: "ep_\($0)", title: "第\($0)集", number: $0) }

        coordinator.register(
            player: oldPlayer,
            drama: drama,
            currentEpisodeIndex: 1,
            allEpisodes: episodes,
            initialPosition: 20.0
        )
        hostView.attachPlayer(oldPlayer)
        coordinator.simulatePiPActiveForTesting()

        // 用户在详情页手动点击第 2 集进入播放器（非系统恢复）
        let playerPiP = PlayerPiPCoordinator()
        XCTAssertNil(playerPiP.checkRestorePiP(dramaId: drama.id, requestedEpisodeIndex: 2), "主动选择不同集数时不应强行接管第1集")

        playerPiP.stopCompetingPiPIfNeeded(forDramaId: drama.id, episodeIndex: 2)
        XCTAssertFalse(coordinator.isPictureInPictureActive)
        XCTAssertNil(oldPlayer.currentItem)
    }

    func testTopMostRestorePresenterOverChildModalPresentsPlayerAndCompletesRestore() async throws {
        let item = AVPlayerItem(url: URL(string: "https://example.com/pip_modal_restore.mp4")!)
        let player = AVPlayer(playerItem: item)
        let hostView = TVGlobalPiPHostUIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        coordinator.bindGlobalHost(view: hostView)

        let drama = Drama(id: "pip_modal_restore_drama", source: "hongguo", title: "顶层恢复展示测试", episodes: 3)
        let episodes = (1...3).map { Episode(id: "ep_\($0)", title: "第\($0)集", number: $0) }

        coordinator.register(
            player: player,
            drama: drama,
            currentEpisodeIndex: 1,
            allEpisodes: episodes,
            initialPosition: 10.0
        )
        hostView.attachPlayer(player)
        coordinator.simulatePiPActiveForTesting()

        var restoredSuccess: Bool?
        coordinator.simulateRestoreRequestForTesting { success in
            restoredSuccess = success
        }
        let session = try XCTUnwrap(coordinator.currentSession)

        // 构建模拟窗口：rootVC 之上已经打开了另一个子弹窗 childModalVC（模拟用户停在其他剧详情/设置弹层时）
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        if let scene { window.windowScene = scene }
        let rootVC = UIViewController()
        window.rootViewController = rootVC
        window.makeKeyAndVisible()
        defer {
            rootVC.dismiss(animated: false)
            window.isHidden = true
            coordinator.stopPictureInPicture(preservePlayerForRestore: false)
        }

        let childModalVC = UIViewController()
        childModalVC.modalPresentationStyle = .fullScreen
        rootVC.present(childModalVC, animated: false)

        var usedRootCover = false
        TVPictureInPictureRestorePresenter.present(
            session: session,
            from: rootVC,
            canUseRootCover: true,
            onUseRootCover: { usedRootCover = true }
        )
        XCTAssertFalse(usedRootCover, "存在子模态页面时绝不能把恢复请求丢给被阻塞的根 cover")

        let deadline = Date().addingTimeInterval(3.0)
        while restoredSuccess == nil && Date() < deadline {
            try await Task.sleep(nanoseconds: 50_000_000)
        }

        XCTAssertTrue(childModalVC.presentedViewController is TVPiPRestoreHostingController, "应成功从顶层子页面呈递全屏播放器")
        XCTAssertEqual(restoredSuccess, true, "呈递后播放器 onAppear 应自动完成画中画恢复回调")
        XCTAssertTrue(coordinator.hasTransferredPlayerToForeground)
        XCTAssertNotNil(player.currentItem)
    }
}
