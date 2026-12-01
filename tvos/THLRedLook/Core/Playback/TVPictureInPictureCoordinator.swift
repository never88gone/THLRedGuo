import Foundation
import AVKit
import Combine

/// tvOS 原生系统画中画 (Picture in Picture) 全局协调器
@MainActor
public final class TVPictureInPictureCoordinator: NSObject, ObservableObject, AVPictureInPictureControllerDelegate {
    public static let shared = TVPictureInPictureCoordinator()
    public static let didFinishRestoreNotification = Notification.Name("THLRedLook.PiPDidFinishRestore")

    /// 设备是否支持系统画中画
    public var isPictureInPictureSupported: Bool {
        AVPictureInPictureController.isPictureInPictureSupported()
    }

    /// 当前画中画是否处于活跃运行状态
    @Published public private(set) var isPictureInPictureActive: Bool = false

    /// 是否正在进入画中画过渡期
    @Published public private(set) var isStartingPiP: Bool = false

    /// 当前画中画会话数据
    @Published public private(set) var currentSession: TVPictureInPictureSession?

    /// 请求恢复全屏播放界面的信号
    @Published public var shouldRestoreFullScreen: Bool = false

    /// 全局常驻宿主视图 (挂载在 MainTabView，永不被销毁)
    public private(set) weak var globalHostView: TVGlobalPiPHostUIView?

    /// 当前绑定的控制器与播放器
    public private(set) weak var activeController: AVPictureInPictureController?
    public private(set) var activePlayer: AVPlayer?
    public var hasRestoreCompletionHandler: Bool { restoreCompletionHandler != nil }

    private var restoreCompletionHandler: ((Bool) -> Void)?
    private var restoreTimeoutWorkItem: DispatchWorkItem?
    private var progressSaveTimer: Timer?
    @Published public private(set) var isRestoring: Bool = false
    @Published public private(set) var hasTransferredPlayerToForeground: Bool = false
    private weak var activeForegroundPlayer: AVPlayer?
    private var foregroundPresentations: [UUID: String] = [:]
    private var isSwitchingNextEpisodeInPiP: Bool = false

    public override init() {
        super.init()
        setupItemEndNotification()
    }

    private func setupItemEndNotification() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handlePlayerItemDidPlayToEndTime(_:)),
            name: .AVPlayerItemDidPlayToEndTime,
            object: nil
        )
    }

    // MARK: - 全局常驻宿主绑定

    public func bindGlobalHost(view: TVGlobalPiPHostUIView) {
        self.globalHostView = view
        if let controller = view.pipController {
            controller.delegate = self
            self.activeController = controller
        }
        NSLog("🎬 [TVPiPCoordinator] 成功绑定常驻全局画中画宿主容器")
    }

    // MARK: - 控制器与播放上下文注册

    public func register(
        controller: AVPictureInPictureController? = nil,
        player: AVPlayer,
        drama: Drama,
        currentEpisodeIndex: Int,
        allEpisodes: [Episode],
        initialPosition: Double = 0,
        playbackPlan: PlaybackPlan? = nil
    ) {
        if (isPictureInPictureActive || isStartingPiP || isRestoring),
           let active = self.activePlayer,
           active !== player {
            return
        }

        let targetController = globalHostView?.pipController ?? controller ?? activeController

        // 关键防抖：如果画中画未处于激活状态，且播放的剧集、集数、播放源与控制器均未改变，直接复用既有会话，
        // 严禁在此高频重复给 @Published currentSession 赋值，彻底杜绝引发 SwiftUI 根视图 AttributeGraph 无限重绘死循环
        if let current = self.currentSession,
           current.drama.id == drama.id,
           current.episodeIndex == currentEpisodeIndex,
           current.playbackPlan?.url == playbackPlan?.url,
           self.activeController === targetController,
           self.activePlayer === player,
           !isPictureInPictureActive {
            return
        }

        if let ctrl = targetController, self.activeController !== ctrl {
            self.activeController = ctrl
            ctrl.delegate = self
        }
        if self.activePlayer !== player {
            self.activePlayer = player
        }

        let newSession = TVPictureInPictureSession(
            drama: drama,
            episodeIndex: currentEpisodeIndex,
            allEpisodes: allEpisodes,
            currentPosition: initialPosition,
            playbackPlan: playbackPlan
        )
        if self.currentSession != newSession {
            self.currentSession = newSession
        }
    }

    public func unregister(controller: AVPictureInPictureController) {
        guard activeController === controller else { return }
        if !isPictureInPictureActive && !isStartingPiP {
            self.activeController = nil
            self.activePlayer = nil
            self.currentSession = nil
        }
    }

    /// 退出全屏播放器时清理上下文（画中画未激活时彻底释放对播放器和会话的强引用）
    public func unregisterPlaybackContext() {
        if !isPictureInPictureActive && !isStartingPiP {
            self.activeController = nil
            self.activePlayer = nil
            self.currentSession = nil
            self.globalHostView?.detachPlayer()
        }
    }

    // MARK: - 触发操作

    public func startPictureInPicture(
        player: AVPlayer? = nil,
        drama: Drama? = nil,
        currentEpisodeIndex: Int? = nil,
        allEpisodes: [Episode]? = nil,
        initialPosition: Double? = nil,
        playbackPlan: PlaybackPlan? = nil
    ) {
        guard isPictureInPictureSupported else {
            NSLog("⚠️ [TVPiPCoordinator] 当前环境不支持画中画")
            return
        }

        if let p = player, let d = drama, let ep = currentEpisodeIndex, let eps = allEpisodes {
            if (isPictureInPictureActive || isStartingPiP), let existing = activePlayer, existing !== p {
                stopPictureInPicture()
            }
            register(
                player: p,
                drama: d,
                currentEpisodeIndex: ep,
                allEpisodes: eps,
                initialPosition: initialPosition ?? 0,
                playbackPlan: playbackPlan
            )
        }

        // 优先使用全局常驻宿主挂接播放器启动画中画（保障退出全屏后图层依然存活）
        if let host = globalHostView, let globalPip = host.pipController {
            host.attachPlayer(self.activePlayer)
            self.activeController = globalPip
            globalPip.delegate = self

            if globalPip.isPictureInPicturePossible {
                isStartingPiP = true
                globalPip.startPictureInPicture()
                NSLog("🎬 [TVPiPCoordinator] 通过全局宿主启动系统画中画")
                return
            }
        }

        // 回退机制：使用局部注册的控制器启动
        guard let controller = activeController, controller.isPictureInPicturePossible else {
            NSLog("⚠️ [TVPiPCoordinator] 画中画暂不可用 (尚未就绪)")
            return
        }
        isStartingPiP = true
        controller.startPictureInPicture()
        NSLog("🎬 [TVPiPCoordinator] 通过局部控制器启动系统画中画")
    }

    public var canReplaceContentInActivePiP: Bool {
        (isPictureInPictureActive || isStartingPiP) && !isRestoring && activePlayer != nil
    }

    public func registerForegroundPresentation(token: UUID, dramaId: String) {
        foregroundPresentations[token] = dramaId
    }

    public func unregisterForegroundPresentation(token: UUID) {
        foregroundPresentations.removeValue(forKey: token)
    }

    public func hasForegroundPresentation(forDramaId dramaId: String) -> Bool {
        foregroundPresentations.values.contains(dramaId)
    }

    /// 使用新播放视频内容无缝替换当前活跃画中画中的视频，保持画中画持续开启且全局仅保留单一播放器
    @discardableResult
    public func replaceActivePiPContent(
        with newItem: AVPlayerItem,
        replacingCandidatePlayer: AVPlayer? = nil,
        drama: Drama,
        episodeIndex: Int,
        allEpisodes: [Episode],
        position: Double = 0,
        playbackPlan: PlaybackPlan? = nil
    ) -> AVPlayer? {
        guard canReplaceContentInActivePiP, let hostPlayer = activePlayer else { return nil }

        if currentSession?.drama.id != drama.id || currentSession?.episodeIndex != episodeIndex {
            saveCurrentProgressToStore()
        }

        let itemToAttach: AVPlayerItem
        if let candidate = replacingCandidatePlayer, candidate !== hostPlayer {
            candidate.pause()
            candidate.replaceCurrentItem(with: nil)
            // 同一 AVPlayerItem 实例在 AVFoundation 中终身仅能绑定一个 AVPlayer，从预热/缓存播放器切换进画中画宿主时需基于同源 AVAsset 重建未绑定 item
            itemToAttach = AVPlayerItem(asset: newItem.asset)
        } else {
            itemToAttach = newItem
        }

        if let prevForeground = activeForegroundPlayer, prevForeground !== hostPlayer {
            prevForeground.pause()
            prevForeground.replaceCurrentItem(with: nil)
        }

        if let host = globalHostView {
            if host.playerLayer.player !== hostPlayer {
                host.attachPlayer(hostPlayer)
            }
            if let globalPip = host.pipController {
                self.activeController = globalPip
                globalPip.delegate = self
            }
        }

        hostPlayer.isMuted = false
        hostPlayer.volume = 1.0
        hostPlayer.pause()
        hostPlayer.rate = 0
        if hostPlayer.currentItem !== itemToAttach {
            hostPlayer.replaceCurrentItem(with: itemToAttach)
        }

        currentSession = TVPictureInPictureSession(
            drama: drama,
            episodeIndex: episodeIndex,
            allEpisodes: allEpisodes,
            currentPosition: position,
            playbackPlan: playbackPlan
        )
        activeForegroundPlayer = hostPlayer
        NSLog("🎬 [TVPiPCoordinator] 已用新视频替换当前画中画内容: drama='%@', episode=%d", drama.title, episodeIndex)
        return hostPlayer
    }

    public func stopIfActiveForDifferentPlayback(
        dramaId: String,
        episodeIndex: Int? = nil,
        activePlayerCandidate: AVPlayer? = nil
    ) {
        if canReplaceContentInActivePiP {
            return
        }
        let hasDanglingRestorePiP = isRestoring && activePlayer != nil
        guard hasDanglingRestorePiP || isPictureInPictureActive || isStartingPiP else { return }
        if let candidate = activePlayerCandidate, candidate === activePlayer {
            if episodeIndex == nil || currentSession?.episodeIndex == episodeIndex {
                return
            }
        }
        stopPictureInPicture(preservePlayerForRestore: false)
    }

    /// 注册当前正在前台发声的播放器，并立即关停任何竞争性的其他有声播放器实例
    public func registerActiveAudioPlayer(_ player: AVPlayer) {
        if let prevForeground = activeForegroundPlayer, prevForeground !== player {
            prevForeground.pause()
            prevForeground.replaceCurrentItem(with: nil)
        }
        if let pipPlayer = activePlayer, pipPlayer !== player {
            stopPictureInPicture(preservePlayerForRestore: false)
        }
        activeForegroundPlayer = player
    }

    public func beginRestoreTransfer() {
        isRestoring = true
        hasTransferredPlayerToForeground = true
        restoreTimeoutWorkItem?.cancel()
        restoreTimeoutWorkItem = nil
    }

    public func stopPictureInPicture(preservePlayerForRestore: Bool = false) {
        if preservePlayerForRestore {
            isRestoring = true
            hasTransferredPlayerToForeground = true
        }
        let restoring = preservePlayerForRestore || (isRestoring && hasTransferredPlayerToForeground)
        globalHostView?.pipController?.stopPictureInPicture()
        if activeController !== globalHostView?.pipController {
            activeController?.stopPictureInPicture()
        }
        isPictureInPictureActive = false
        isStartingPiP = false

        if !restoring {
            // 主动停止或恢复失败/改播新视频时，立即停止音频、清空回调并释放旧播放器，杜绝双声音
            restoreTimeoutWorkItem?.cancel()
            restoreTimeoutWorkItem = nil
            isRestoring = false
            hasTransferredPlayerToForeground = false
            shouldRestoreFullScreen = false
            if let completion = restoreCompletionHandler {
                restoreCompletionHandler = nil
                completion(false)
            }
            stopPeriodicProgressSaving()
            if activeForegroundPlayer === activePlayer {
                activeForegroundPlayer = nil
            }
            activePlayer?.pause()
            activePlayer?.replaceCurrentItem(with: nil)
            globalHostView?.detachPlayer()
            activePlayer = nil
            activeController = nil
            currentSession = nil
        }
    }

    public func updatePlaybackProgress(position: Double) {
        if var session = currentSession {
            session.currentPosition = position
            self.currentSession = session
        }
    }

    public func markRestoreHandled() {
        shouldRestoreFullScreen = false
    }

    public func completeRestore(success: Bool) {
        restoreTimeoutWorkItem?.cancel()
        restoreTimeoutWorkItem = nil
        shouldRestoreFullScreen = false
        if let completion = restoreCompletionHandler {
            restoreCompletionHandler = nil
            completion(success)
        }
        if success {
            hasTransferredPlayerToForeground = true
        } else {
            isRestoring = false
            hasTransferredPlayerToForeground = false
        }
    }

    // MARK: - 画中画模式下的自动连续播放功能

    @objc private func handlePlayerItemDidPlayToEndTime(_ notification: Notification) {
        Task { @MainActor in
            guard self.isPictureInPictureActive, !self.isStartingPiP else { return }
            guard let endedItem = notification.object as? AVPlayerItem,
                  let currentItem = self.activePlayer?.currentItem,
                  endedItem === currentItem else { return }
            await self.playNextEpisodeInPiP()
        }
    }

    public func playNextEpisodeInPiP() async {
        guard !isSwitchingNextEpisodeInPiP else { return }
        guard let session = currentSession else { return }
        guard session.episodeIndex < session.allEpisodes.count else {
            NSLog("🎬 [TVPiPCoordinator] 画中画已连播至全剧最后一集 (%d 集)", session.allEpisodes.count)
            saveCurrentProgressToStore()
            return
        }

        isSwitchingNextEpisodeInPiP = true
        defer { isSwitchingNextEpisodeInPiP = false }

        let nextIndex = session.episodeIndex + 1
        let nextEp = session.allEpisodes.first { $0.number == nextIndex }
        NSLog("🎬 [TVPiPCoordinator] 画中画自动切集: 即将播放第 %d 集 · %@", nextIndex, session.drama.title)

        do {
            let plan = try await NativeRepository.shared.resolvePlayback(
                drama: session.drama,
                episode: nextEp,
                episodeIndex: nextIndex,
                quality: 0
            )
            let prepared = try await PlaybackAssetFactory.prepare(plan)
            let newItem = AVPlayerItem(asset: prepared.asset)

            self.activePlayer?.replaceCurrentItem(with: newItem)
            self.activePlayer?.play()

            self.currentSession?.episodeIndex = nextIndex
            self.currentSession?.currentPosition = 0
            self.currentSession?.playbackPlan = plan

            saveCurrentProgressToStore()
            NSLog("🎬 [TVPiPCoordinator] 画中画已起播第 %d 集", nextIndex)
        } catch {
            NSLog("❌ [TVPiPCoordinator] 画中画切下一集失败: %@", error.localizedDescription)
        }
    }

    // MARK: - AVPictureInPictureControllerDelegate 回调

    public func pictureInPictureControllerWillStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        NSLog("🎬 [TVPiPCoordinator] 即将启动画中画")
        isStartingPiP = true
    }

    public func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        NSLog("🎬 [TVPiPCoordinator] 画中画已成功启动")
        isStartingPiP = false
        isPictureInPictureActive = true
        startPeriodicProgressSaving()
    }

    public func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        NSLog("❌ [TVPiPCoordinator] 画中画启动失败: %@", error.localizedDescription)
        isStartingPiP = false
        isPictureInPictureActive = false
        globalHostView?.detachPlayer()
    }

    public func pictureInPictureControllerWillStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        NSLog("🎬 [TVPiPCoordinator] 即将退出画中画")
        stopPeriodicProgressSaving()
    }

    public func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        NSLog("🎬 [TVPiPCoordinator] 画中画已退出 (isRestoring=%@, transferred=%@)", String(describing: isRestoring), String(describing: hasTransferredPlayerToForeground))
        let wasTransferred = isRestoring && hasTransferredPlayerToForeground
        restoreTimeoutWorkItem?.cancel()
        restoreTimeoutWorkItem = nil
        isPictureInPictureActive = false
        isStartingPiP = false
        isRestoring = false
        hasTransferredPlayerToForeground = false
        shouldRestoreFullScreen = false
        stopPeriodicProgressSaving()
        globalHostView?.detachPlayer()

        let restoredPlayer = activePlayer
        if !wasTransferred {
            // 若未能成功把播放器移交至前台（用户主动关闭小窗，或系统恢复回调超时/失败），必须暂停并销毁旧播放器
            if let completion = restoreCompletionHandler {
                restoreCompletionHandler = nil
                completion(false)
            }
            saveCurrentProgressToStore()
            if activeForegroundPlayer === activePlayer {
                activeForegroundPlayer = nil
            }
            activePlayer?.pause()
            activePlayer?.replaceCurrentItem(with: nil)
        }
        activePlayer = nil
        activeController = nil
        currentSession = nil
        if wasTransferred, let restoredPlayer {
            NotificationCenter.default.post(name: Self.didFinishRestoreNotification, object: restoredPlayer)
        }
    }

    public func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        NSLog("🎬 [TVPiPCoordinator] 收到从小窗全屏恢复请求")
        restoreTimeoutWorkItem?.cancel()
        isRestoring = true
        hasTransferredPlayerToForeground = false
        restoreCompletionHandler = completionHandler
        shouldRestoreFullScreen = true

        let timeout = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isRestoring, !self.hasTransferredPlayerToForeground, self.restoreCompletionHandler != nil else { return }
                NSLog("⚠️ [TVPiPCoordinator] 全屏恢复超时未完成UI切换，终止恢复标记并允许安全重入")
                self.completeRestore(success: false)
            }
        }
        restoreTimeoutWorkItem = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: timeout)
    }

    func clearForegroundPresentationsForTesting() {
        foregroundPresentations.removeAll()
    }

    func simulatePiPActiveForTesting() {
        isStartingPiP = false
        isPictureInPictureActive = true
    }

    func simulateRestoreRequestForTesting(_ completionHandler: @escaping (Bool) -> Void) {
        restoreTimeoutWorkItem?.cancel()
        isRestoring = true
        hasTransferredPlayerToForeground = false
        restoreCompletionHandler = completionHandler
        shouldRestoreFullScreen = true
    }

    func simulatePiPDidStopForTesting() {
        let wasTransferred = isRestoring && hasTransferredPlayerToForeground
        restoreTimeoutWorkItem?.cancel()
        restoreTimeoutWorkItem = nil
        isPictureInPictureActive = false
        isStartingPiP = false
        isRestoring = false
        hasTransferredPlayerToForeground = false
        shouldRestoreFullScreen = false
        stopPeriodicProgressSaving()
        globalHostView?.detachPlayer()

        let restoredPlayer = activePlayer
        if !wasTransferred {
            if let completion = restoreCompletionHandler {
                restoreCompletionHandler = nil
                completion(false)
            }
            saveCurrentProgressToStore()
            if activeForegroundPlayer === activePlayer {
                activeForegroundPlayer = nil
            }
            activePlayer?.pause()
            activePlayer?.replaceCurrentItem(with: nil)
        }
        activePlayer = nil
        activeController = nil
        currentSession = nil
        if wasTransferred, let restoredPlayer {
            NotificationCenter.default.post(name: Self.didFinishRestoreNotification, object: restoredPlayer)
        }
    }

    // MARK: - 内部进度保存与生命周期支持

    private func startPeriodicProgressSaving() {
        stopPeriodicProgressSaving()
        progressSaveTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.saveCurrentProgressToStore()
            }
        }
    }

    private func stopPeriodicProgressSaving() {
        progressSaveTimer?.invalidate()
        progressSaveTimer = nil
    }

    private func saveCurrentProgressToStore() {
        guard let session = currentSession, let player = activePlayer else { return }
        let seconds = CMTimeGetSeconds(player.currentTime())
        let dur = CMTimeGetSeconds(player.currentItem?.duration ?? .zero)
        let effectivePos = seconds.isFinite && seconds > 0 ? seconds : session.currentPosition
        let effectiveDur = dur.isFinite && dur > 0 ? dur : 0

        LocalStore.shared.recordWatch(
            drama: session.drama,
            episode: session.episodeIndex,
            position: effectivePos,
            duration: effectiveDur
        )
    }
}
