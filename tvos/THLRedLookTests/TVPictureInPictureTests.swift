import XCTest
import AVKit
import SwiftUI
@testable import THLRedLookFramework

@MainActor
final class TVPictureInPictureTests: XCTestCase {
    private var coordinator: TVPictureInPictureCoordinator!

    override func setUp() async throws {
        try await super.setUp()
        coordinator = TVPictureInPictureCoordinator.shared
        coordinator.stopPictureInPicture(preservePlayerForRestore: false)
        coordinator.clearForegroundPresentationsForTesting()
    }

    override func tearDown() async throws {
        coordinator.stopPictureInPicture(preservePlayerForRestore: false)
        coordinator.clearForegroundPresentationsForTesting()
        try await super.tearDown()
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

    func testPlayingAnotherVideoReplacesActivePiPContentAndKeepsSingleAudio() {
        let oldItem = AVPlayerItem(url: URL(string: "https://example.com/pip_drama_a.mp4")!)
        let player = AVPlayer(playerItem: oldItem)
        let hostView = TVGlobalPiPHostUIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        coordinator.bindGlobalHost(view: hostView)

        let dramaA = Drama(id: "pip_drama_a", source: "hongguo", title: "剧A", episodes: 2)
        let episodesA = [Episode(id: "a1", title: "第1集", number: 1)]
        coordinator.register(
            player: player,
            drama: dramaA,
            currentEpisodeIndex: 1,
            allEpisodes: episodesA,
            initialPosition: 5.0
        )
        hostView.attachPlayer(player)
        coordinator.simulatePiPActiveForTesting()
        XCTAssertTrue(coordinator.isPictureInPictureActive)
        defer { coordinator.stopPictureInPicture(preservePlayerForRestore: false) }

        // 用户在画中画活跃期间又播放剧 B，应保持画中画开启并把画面和会话无缝替换成剧 B（同一唯一播放器）
        let dramaB = Drama(id: "pip_drama_b", source: "hongguo", title: "剧B", episodes: 3)
        let episodesB = (1...3).map { Episode(id: "b\($0)", title: "第\($0)集", number: $0) }
        let newItem = AVPlayerItem(url: URL(string: "https://example.com/pip_drama_b.mp4")!)
        let tempCandidatePlayer = AVPlayer(playerItem: newItem)

        let playerPiP = PlayerPiPCoordinator()
        playerPiP.stopCompetingPiPIfNeeded(forDramaId: dramaB.id, episodeIndex: 2)
        XCTAssertTrue(playerPiP.canReplaceContentInActivePiP, "活跃画中画在播放新视频时不应先被关闭，而应允许替换内容")

        let reusedPlayer = playerPiP.replaceActivePiPContent(
            with: newItem,
            replacingCandidatePlayer: tempCandidatePlayer,
            drama: dramaB,
            episodeIndex: 2,
            allEpisodes: episodesB,
            position: 18.0,
            playbackPlan: nil
        )

        XCTAssertTrue(reusedPlayer === player, "应复用原画中画 AVPlayer，保证只有一个音频源")
        XCTAssertTrue(coordinator.isPictureInPictureActive, "替换视频后画中画应保持开启")
        XCTAssertNotNil(player.currentItem)
        XCTAssertTrue((player.currentItem?.asset as? AVURLAsset)?.url == URL(string: "https://example.com/pip_drama_b.mp4"), "画中画播放器应已切换为新视频资产")
        XCTAssertNil(tempCandidatePlayer.currentItem, "临时候选播放器应解绑 item 并停播，绝不双声")
        XCTAssertEqual(coordinator.currentSession?.drama.id, dramaB.id)
        XCTAssertEqual(coordinator.currentSession?.episodeIndex, 2)
        XCTAssertTrue(hostView.playerLayer.player === player)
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

    func testOpeningDifferentEpisodeReplacesActivePiPInsteadOfHijacking() {
        let oldItem = AVPlayerItem(url: URL(string: "https://example.com/pip_ep1.mp4")!)
        let oldPlayer = AVPlayer(playerItem: oldItem)
        let hostView = TVGlobalPiPHostUIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        coordinator.bindGlobalHost(view: hostView)

        let drama = Drama(id: "pip_episode_switch", source: "hongguo", title: "同剧切集替换画中画", episodes: 5)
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
        defer { coordinator.stopPictureInPicture(preservePlayerForRestore: false) }

        // 用户在详情页手动点击第 2 集进入播放器（非系统恢复）
        let playerPiP = PlayerPiPCoordinator()
        XCTAssertNil(playerPiP.checkRestorePiP(dramaId: drama.id, requestedEpisodeIndex: 2), "主动选择不同集数时不应强行接管切回第1集")
        XCTAssertTrue(playerPiP.canReplaceContentInActivePiP)

        let ep2Item = AVPlayerItem(url: URL(string: "https://example.com/pip_ep2.mp4")!)
        let model = PlayerViewModel(drama: drama, allEpisodes: episodes, initialEpisodeIndex: 2)
        model.startPlaybackWithItem(item: ep2Item, seekTo: 0)

        XCTAssertTrue(coordinator.isPictureInPictureActive)
        XCTAssertTrue(model.player === oldPlayer)
        XCTAssertTrue(oldPlayer.currentItem === ep2Item)
        XCTAssertEqual(coordinator.currentSession?.episodeIndex, 2)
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

    func testStartingPiPKeepsPlayerPageVisibleAndRestoresInPlace() async throws {
        let item = AVPlayerItem(url: URL(string: "https://example.com/pip_stay_on_page.mp4")!)
        let player = AVPlayer(playerItem: item)
        let hostView = TVGlobalPiPHostUIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        coordinator.bindGlobalHost(view: hostView)

        let drama = Drama(id: "pip_stay_drama", source: "hongguo", title: "留在当前页测试", episodes: 3)
        let episodes = (1...3).map { Episode(id: "ep_\($0)", title: "第\($0)集", number: $0) }

        var dismissCount = 0
        let playerView = TVPlayerView(
            drama: drama,
            episodes: episodes,
            initialEpisodeIndex: 1,
            onDismiss: { dismissCount += 1 }
        )

        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        if let scene { window.windowScene = scene }
        let rootVC = UIHostingController(rootView: playerView)
        window.rootViewController = rootVC
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            coordinator.stopPictureInPicture(preservePlayerForRestore: false)
        }

        try await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertTrue(coordinator.hasForegroundPresentation(forDramaId: drama.id), "播放器出现后应注册当前前台播放页")

        // 开启画中画后绝不能自动退出当前页面
        coordinator.register(player: player, drama: drama, currentEpisodeIndex: 1, allEpisodes: episodes, initialPosition: 8.0)
        hostView.attachPlayer(player)
        coordinator.simulatePiPActiveForTesting()
        try await Task.sleep(nanoseconds: 150_000_000)

        XCTAssertEqual(dismissCount, 0, "开启画中画后绝不能自动退出当前播放页")
        XCTAssertTrue(coordinator.hasForegroundPresentation(forDramaId: drama.id))

        // 发起系统画中画恢复：原播放页仍在屏幕上，应就地接管且外层不得重复弹第二个播放器
        var restoredSuccess: Bool?
        coordinator.simulateRestoreRequestForTesting { success in
            restoredSuccess = success
        }
        var extraCoverUsed = false
        TVPictureInPictureRestorePresenter.present(
            session: try XCTUnwrap(coordinator.currentSession),
            from: rootVC,
            canUseRootCover: true,
            onUseRootCover: { extraCoverUsed = true }
        )
        XCTAssertFalse(extraCoverUsed, "原播放页还在前台时不应再弹出重复的播放器页")

        let deadline = Date().addingTimeInterval(2.0)
        while restoredSuccess == nil && Date() < deadline {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(restoredSuccess, true)
        XCTAssertNil(rootVC.presentedViewController, "应直接回到原本播放页，不额外堆叠新窗口")
    }

    func testSceneBackgroundDuringActivePiPKeepsPlaybackAlive() {
        let item = AVPlayerItem(url: URL(string: "https://example.com/pip_bg_keepalive.mp4")!)
        let hostView = TVGlobalPiPHostUIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        coordinator.bindGlobalHost(view: hostView)

        let drama = Drama(id: "pip_bg_keepalive", source: "hongguo", title: "后台画中画保活", episodes: 2)
        let episodes = [Episode(id: "1", title: "第1集", number: 1)]
        let model = PlayerViewModel(drama: drama, allEpisodes: episodes)
        model.startPlaybackWithItem(item: item, seekTo: 0)
        coordinator.register(player: model.player!, drama: drama, currentEpisodeIndex: 1, allEpisodes: episodes)
        coordinator.simulatePiPActiveForTesting()
        defer { coordinator.stopPictureInPicture(preservePlayerForRestore: false) }

        XCTAssertTrue(model.wantsPlayback)
        model.setSceneActive(false)
        XCTAssertTrue(model.wantsPlayback, "画中画活跃期间 App 进入后台时不能暂停画中画播放意图")
    }
}
