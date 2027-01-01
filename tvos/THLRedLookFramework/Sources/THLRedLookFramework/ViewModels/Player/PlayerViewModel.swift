import Foundation
import AVFoundation
import AVKit
import MediaPlayer
import Combine
import SwiftUI

@MainActor
public final class PlayerViewModel: ObservableObject {
    @Published public var player: AVPlayer?
    @Published public var isPlaying: Bool = false
    @Published public private(set) var wantsPlayback: Bool = true
    @Published public private(set) var isBuffering: Bool = false
    @Published public var currentTime: Double = 0 {
        didSet { playbackClockDate = Date() }
    }
    @Published public var duration: Double = 0
    @Published public var currentEpisodeIndex: Int
    @Published public var plan: PlaybackPlan?
    @Published public var selectedQuality: Int = 0
    @Published public private(set) var requestedQuality: Int = 0
    @Published public var playbackRate: Float = 1.0
    public var isControlsVisible: Bool { get { visibilityCoordinator.isControlsVisible } set { visibilityCoordinator.isControlsVisible = newValue } }
    @Published public var isEpisodeDrawerVisible: Bool = false
    @Published public var isCommentDrawerVisible: Bool = false
    @Published public var isDanmakuSettingsVisible: Bool = false
    @Published public var isSpeedSheetVisible: Bool = false
    @Published public var isQualitySheetVisible: Bool = false
    public var isAnyDrawerVisible: Bool {
        isEpisodeDrawerVisible
            || isCommentDrawerVisible
            || isDanmakuSettingsVisible
            || isSpeedSheetVisible
            || isQualitySheetVisible
    }

    public func shouldShowWakeArea(isInteractive: Bool, isShowingInPiP: Bool) -> Bool {
        isInteractive && !isShowingInPiP && !isControlsVisible && !isAnyDrawerVisible && errorMessage == nil
    }

    public func shouldShowControlsOverlay(isShowingInPiP: Bool) -> Bool {
        !isShowingInPiP && isControlsVisible && (errorMessage == nil || keepControlsVisible) && !isAnyDrawerVisible
    }

    public var shouldShowErrorOverlay: Bool {
        errorMessage != nil && !isAnyDrawerVisible
    }

    public func canHandlePictureMoveCommand(isInteractive: Bool, isSwitchingFeed: Bool) -> Bool {
        isInteractive && !isSwitchingFeed && !isControlsVisible && !isAnyDrawerVisible
    }

    public func canHandlePicturePanGesture() -> Bool {
        !isControlsVisible && !isAnyDrawerVisible
    }

    public func canHandlePicturePlayPauseCommand() -> Bool {
        !isControlsVisible && !isAnyDrawerVisible
    }
    @Published public var isLoading: Bool = true
    @Published public var isSeamlessTransitioning: Bool = false
    @Published public var errorMessage: String?
    @Published public private(set) var errorCode: String?
    public var shouldPromptSourceReset: Bool {
        #if THL_APPSTORE_NO_BUILTIN_SOURCE
        return false
        #else
        return Self.shouldPromptSourceReset(
            errorCode: errorCode,
            dramaSource: drama.source,
            activeSourceId: JSSourceService.shared.activeSourceId
        )
        #endif
    }

    static func shouldPromptSourceReset(errorCode: String?, dramaSource: String, activeSourceId: String) -> Bool {
        #if THL_APPSTORE_NO_BUILTIN_SOURCE
        return false
        #else
        let sourceId = dramaSource.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let activeId = activeSourceId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let isOfficialHongguo = sourceId == "hongguo" || (sourceId.isEmpty && (activeId.isEmpty || activeId == "hongguo"))
        return errorCode == "EMPTY_RESPONSE" && isOfficialHongguo
        #endif
    }
    public var transitionEpoch: Int { visibilityCoordinator.transitionEpoch }
    public var toastMessage: String? { get { visibilityCoordinator.toastMessage } set { visibilityCoordinator.toastMessage = newValue } }
    @Published public var nextEpisodeCountdown: Int?
    @Published public var relatedSeasons: [Drama] = []
    @Published public var switchSeasonDrama: Drama?
    public var restoreFocusTarget: PlayerOverlayFocusTarget?
    @Published public private(set) var drama: Drama
    @Published public var allEpisodes: [Episode]
    public var keepControlsVisible: Bool = false
    public var onFeedEndReached: (() -> Void)? = nil
    public private(set) var playbackClockDate = Date()

    // 独立功能服务组件（根据功能拆分，杜绝扩展）
    let danmakuManager: PlayerDanmakuManager
    private let visibilityCoordinator: PlayerControlsVisibilityCoordinator
    private let seekCoordinator = PlayerSeekCoordinator()
    private let remoteCoordinator = PlayerRemoteCommandCoordinator()
    private let prefetchCoordinator: PlayerPrefetchCoordinator
    private let recoveryCoordinator: PlayerRecoveryCoordinator
    private let playbackPreparer: PlayerPlaybackPreparer
    private let observerManager = PlayerObserverManager()
    private let progressTracker: PlayerProgressTracker
    private let pipCoordinator = PlayerPiPCoordinator()

    public var isPictureInPictureSupported: Bool { pipCoordinator.isSupported }
    public var pipController: AVPictureInPictureController? { get { pipCoordinator.pipController } set { pipCoordinator.pipController = newValue } }
    public var danmakuEnabled: Bool { get { danmakuManager.danmakuEnabled } set { danmakuManager.setDanmakuEnabled(newValue) } }
    public var danmakuStyle: TVDanmakuStyle { get { danmakuManager.danmakuStyle } set { danmakuManager.updateStyle(newValue) } }
    public var activeDanmakus: [DanmakuItem] { danmakuManager.activeDanmakus }
    public var qualityOptions: [Int] { [0] + Set(plan?.qualities.filter { $0 > 0 } ?? []).sorted(by: >) }
    public func toggleDanmaku() { danmakuManager.toggleDanmaku() }

    public func startPictureInPicture() {
        guard isPictureInPictureSupported else { showToast("当前设备不支持系统画中画"); return }
        guard let p = self.player else { showToast("播放器准备中，请稍候..."); return }
        hideControls()
        showToast("已开启画中画，按 Menu 返回主界面可持续悬浮播放")
        TVPictureInPictureCoordinator.shared.startPictureInPicture(
            player: p, drama: self.drama, currentEpisodeIndex: self.currentEpisodeIndex,
            allEpisodes: self.allEpisodes, initialPosition: self.currentTime, playbackPlan: self.plan
        )
    }

    public var isSeeking: Bool { seekCoordinator.isSeeking }
    private var playbackGeneration = 0
    private var preparationTask: Task<Void, Never>?
    private var bufferingDebounceTask: Task<Void, Never>?
    private var rawBuffering = false
    private var isSceneActive = true
    private var resumeAfterInterruption = false
    private var reachedEnd = false
    private var isVisible = false
    private var closed = false
    private var playIntent: Bool { get { wantsPlayback } set { wantsPlayback = newValue } }
    private var decryptedURL: URL?
    private let initialPreloadedPlan: PlaybackPlan?
    private let isFeedMode: Bool
    private var lastTogglePlayPauseTime: Date = .distantPast
    private var cancellables = Set<AnyCancellable>()

    public init(
        drama: Drama, allEpisodes: [Episode], initialEpisodeIndex: Int = 1,
        initialPosition: Double = 0, initialShowControls: Bool = false, keepControlsVisible: Bool = false,
        initialShowDrawer: Bool = false, initialShowCommentDrawer: Bool = false, initialRestoreFocusTarget: PlayerOverlayFocusTarget? = nil,
        preloadedPlan: PlaybackPlan? = nil, isFeedMode: Bool = false,
        repository: NativeRepository = .shared, preloadingRepository: NativeRepository? = nil,
        store: LocalStore = .shared, diagnostics: SourceDiagnostics = .shared
    ) {
        self.drama = drama; self.allEpisodes = allEpisodes
        self.currentEpisodeIndex = initialEpisodeIndex; self.currentTime = initialPosition
        self.visibilityCoordinator = PlayerControlsVisibilityCoordinator(initialVisible: (initialShowDrawer || initialShowCommentDrawer) ? false : initialShowControls)
        self.isEpisodeDrawerVisible = initialShowDrawer; self.isCommentDrawerVisible = initialShowCommentDrawer; self.keepControlsVisible = keepControlsVisible
        self.restoreFocusTarget = initialRestoreFocusTarget; self.initialPreloadedPlan = preloadedPlan
        self.isFeedMode = isFeedMode
        self.danmakuManager = PlayerDanmakuManager(store: store, repository: repository)
        self.prefetchCoordinator = PlayerPrefetchCoordinator(preloadingRepository: preloadingRepository ?? .preloading)
        self.recoveryCoordinator = PlayerRecoveryCoordinator(diagnostics: diagnostics)
        self.playbackPreparer = PlayerPlaybackPreparer(repository: repository, store: store)
        self.progressTracker = PlayerProgressTracker(store: store)

        let defaultRate = Float(store.defaultPlaybackRate)
        if defaultRate >= 0.25 && defaultRate <= 3.0 {
            self.playbackRate = defaultRate
        }

        visibilityCoordinator.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        danmakuManager.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
    }

    public func restoreSavedProgress() {
        guard !isVisible, let entry = progressTracker.restoreSavedProgress(dramaId: drama.id) else { return }
        currentEpisodeIndex = entry.episode; currentTime = entry.position; duration = entry.duration
    }
    public func bindPictureInPictureController(_ controller: AVPictureInPictureController) {
        self.pipController = controller
        pipCoordinator.register(player: player, drama: drama, currentEpisodeIndex: currentEpisodeIndex, allEpisodes: allEpisodes, currentTime: currentTime, plan: plan)
    }

    @discardableResult
    public func restoreFromPictureInPictureIfActive() -> Bool {
        guard pipCoordinator.isPiPActive || pipCoordinator.isStartingPiP || pipCoordinator.isRestoring else { return false }
        guard let restored = pipCoordinator.checkRestorePiP(dramaId: drama.id, requestedEpisodeIndex: currentEpisodeIndex) else { return false }
        playbackGeneration += 1
        preparationTask?.cancel()
        preparationTask = nil
        recoveryCoordinator.cancel()
        currentTime = restored.position
        currentEpisodeIndex = restored.episode
        if let p = restored.plan { plan = p; selectedQuality = p.quality }
        playIntent = true
        isLoading = false; isSeamlessTransitioning = false; errorMessage = nil; errorCode = nil
        pipCoordinator.registerActiveAudioPlayer(restored.player)
        startPlaybackWithPlayer(restored.player, seekTo: 0, alreadyPrerolled: true)
        isPlaying = (restored.player.timeControlStatus == .playing)
        if restored.player.timeControlStatus == .paused {
            resumePlayerImmediately(restored.player)
        }
        if restored.hasRestoreHandler {
            Task { @MainActor in
                await Task.yield()
                TVPictureInPictureCoordinator.shared.completeRestore(success: true)
            }
        }
        return true
    }

    public func onAppear() {
        guard !isVisible else { return }
        isVisible = true; closed = false
        remoteCoordinator.setup(
            onPlay: { [weak self] in if self?.playIntent == false { self?.togglePlayPause() } },
            onPause: { [weak self] in if self?.playIntent == true { self?.togglePlayPause() } },
            onToggle: { [weak self] in self?.togglePlayPause() }
        )
        progressTracker.startTimer { [weak self] in self?.saveCurrentProgress() }

        if restoreFromPictureInPictureIfActive() {
            return
        }

        pipCoordinator.stopCompetingPiPIfNeeded(forDramaId: drama.id, episodeIndex: currentEpisodeIndex)

        if let preloaded = initialPreloadedPlan, preloaded.isReusable(), !allEpisodes.isEmpty,
           let poolPlayer = VideoCacheManager.shared.takePlayer(for: preloaded.url, namespace: "feed") {
            plan = preloaded; selectedQuality = preloaded.quality
            startPlaybackWithPlayer(poolPlayer, seekTo: currentTime); isLoading = false
            return
        }
        Task { [weak self] in
            guard let self else { return }
            await self.preparePlayback(episodeIndex: self.currentEpisodeIndex, seekTo: self.currentTime)
        }
    }

    public func onDisappear() {
        if pipCoordinator.isPiPActive || pipCoordinator.isStartingPiP {
            playbackGeneration += 1; preparationTask?.cancel(); preparationTask = nil
            recoveryCoordinator.cancel()
            prefetchCoordinator.clearPreloaded(currentDecryptedURL: decryptedURL)
            observerManager.release()
            isVisible = false; saveCurrentProgress(force: true)
            progressTracker.stopTimer(); visibilityCoordinator.invalidate()
            return
        }
        playbackGeneration += 1; preparationTask?.cancel(); preparationTask = nil
        closed = true; resumeAfterInterruption = false; isVisible = false
        recoveryCoordinator.cancel()
        prefetchCoordinator.clearPreloaded(currentDecryptedURL: decryptedURL)
        saveCurrentProgress(force: true)
        progressTracker.stopTimer(); visibilityCoordinator.invalidate()
        releasePlayer()
        pipCoordinator.unregister()
        plan = nil
    }

    private func releasePlayer() {
        bufferingDebounceTask?.cancel(); bufferingDebounceTask = nil; rawBuffering = false
        remoteCoordinator.teardown(); danmakuManager.reset(); observerManager.release()
        seekCoordinator.cancel(); player?.pause(); player?.replaceCurrentItem(with: nil)
        player = nil; isPlaying = false; isBuffering = false
        if let url = decryptedURL { CENCMP4Decryptor.shared.removePlaybackCache(at: url); decryptedURL = nil }
    }

    public func preparePlayback(episodeIndex: Int, seekTo: Double = 0) async {
        await beginPlayback(episodeIndex: episodeIndex, seekTo: seekTo, recovering: false)
    }

    private func beginPlayback(episodeIndex: Int, seekTo: Double, recovering: Bool, preserveIntent: Bool = false) async {
        guard !closed, episodeIndex > 0, seekTo.isFinite else { return }
        pipCoordinator.stopCompetingPiPIfNeeded(forDramaId: drama.id, episodeIndex: episodeIndex, activePlayerCandidate: player)
        prepareForSeamlessTransition()
        saveCurrentProgress(force: true)
        playbackGeneration += 1
        let generation = playbackGeneration
        preparationTask?.cancel(); recoveryCoordinator.cancel()
        bufferingDebounceTask?.cancel(); bufferingDebounceTask = nil; rawBuffering = false
        if !recovering { recoveryCoordinator.reset() }
        if !recovering && !preserveIntent { playIntent = isSceneActive; resumeAfterInterruption = !isSceneActive }
        reachedEnd = false
        if !recovering && seekTo <= 0.5 {
            _ = await prefetchCoordinator.waitForInFlightIfMatching(
                dramaId: drama.id,
                episodeIndex: episodeIndex,
                requestedQuality: requestedQuality
            )
            guard !closed, generation == playbackGeneration else { return }
        }
        prefetchCoordinator.cancel()
        observerManager.release(); player?.pause(); player?.currentItem?.cancelPendingSeeks()
        seekCoordinator.cancel(); danmakuManager.reset()
        currentEpisodeIndex = episodeIndex; currentTime = max(0, seekTo); duration = 0
        errorMessage = nil; errorCode = nil; plan = nil
        if !recovering, let preloaded = prefetchCoordinator.consumePreloaded(
            for: episodeIndex,
            dramaId: drama.id,
            requestedQuality: requestedQuality,
            currentDecryptedURL: decryptedURL
        ) {
            isPlaying = false; isBuffering = false
            isLoading = (preloaded.player == nil)
            plan = preloaded.plan; selectedQuality = preloaded.plan.quality
            let old = decryptedURL; decryptedURL = preloaded.decryptedURL
            let rateMatches = abs(preloaded.playbackRate - playbackRate) < 0.01
            if let prewarmedPlayer = preloaded.player {
                startPlaybackWithPlayer(prewarmedPlayer, seekTo: seekTo, alreadyPrerolled: seekTo <= 0.5 && rateMatches)
            } else {
                startPlaybackWithItem(item: preloaded.playerItem, seekTo: seekTo)
            }
            if let old, old != decryptedURL { CENCMP4Decryptor.shared.removePlaybackCache(at: old) }
            return
        }
        isPlaying = false; isBuffering = false; isLoading = true
        prefetchCoordinator.clearPreloaded(currentDecryptedURL: decryptedURL)
        let task = Task { [weak self] in
            guard let self else { return }
            await remoteCoordinator.configureAudioSession()
            guard !closed, generation == playbackGeneration, !Task.isCancelled else { return }
            do {
                let result = try await playbackPreparer.prepareEpisode(drama: drama, allEpisodes: allEpisodes, episodeIndex: episodeIndex, requestedQuality: requestedQuality, avoidURL: recoveryCoordinator.failedURL)
                guard !closed, generation == playbackGeneration, !Task.isCancelled else {
                    if let url = result.decryptedURL, url != decryptedURL { CENCMP4Decryptor.shared.removePlaybackCache(at: url) }
                    return
                }
                if let resolvedDrama = result.drama { drama = resolvedDrama }
                if let episodes = result.episodes { allEpisodes = episodes }
                plan = result.plan; selectedQuality = result.plan.quality
                let old = decryptedURL; decryptedURL = result.decryptedURL
                startPlaybackWithItem(item: result.playerItem, seekTo: seekTo)
                if let old, old != decryptedURL { CENCMP4Decryptor.shared.removePlaybackCache(at: old) }
            } catch {
                guard !closed, generation == playbackGeneration, !Task.isCancelled, !(error is CancellationError) else { return }
                handlePlaybackError(error: error)
            }
        }
        preparationTask = task; await task.value
        if generation == playbackGeneration { preparationTask = nil }
    }

    public func switchFeedDrama(drama: Drama, allEpisodes: [Episode]? = nil, initialEpisodeIndex: Int = 1, initialPosition: Double = 0, preloadedPlan: PlaybackPlan? = nil) async {
        guard !closed else { return }
        pipCoordinator.stopCompetingPiPIfNeeded(forDramaId: drama.id)
        prepareForSeamlessTransition()
        saveCurrentProgress(force: true)
        playbackGeneration += 1; preparationTask?.cancel(); preparationTask = nil
        bufferingDebounceTask?.cancel(); bufferingDebounceTask = nil; rawBuffering = false
        recoveryCoordinator.reset()
        prefetchCoordinator.clearPreloaded(currentDecryptedURL: decryptedURL)
        observerManager.release()
        player?.pause()
        if let old = decryptedURL { CENCMP4Decryptor.shared.removePlaybackCache(at: old); decryptedURL = nil }
        danmakuManager.reset(); seekCoordinator.cancel()
        self.drama = drama; self.allEpisodes = allEpisodes ?? []
        currentEpisodeIndex = initialEpisodeIndex; currentTime = max(0, initialPosition); duration = 0
        errorMessage = nil; errorCode = nil; plan = nil; isPlaying = false; isBuffering = false; isLoading = true
        reachedEnd = false; playIntent = isSceneActive
        if let plan = preloadedPlan, plan.isReusable(), !self.allEpisodes.isEmpty,
           let cached = VideoCacheManager.shared.takePlayer(for: plan.url, namespace: "feed") {
            self.plan = plan; selectedQuality = plan.quality
            startPlaybackWithPlayer(cached, seekTo: initialPosition)
            return
        }
        await preparePlayback(episodeIndex: initialEpisodeIndex, seekTo: initialPosition)
    }

    private func handlePlaybackError(error: Error, code: String = "") {
        guard !closed else { return }
        let generation = playbackGeneration
        recoveryCoordinator.requestRecovery(
            reason: error.localizedDescription, code: code, error: error, drama: drama, episodeIndex: currentEpisodeIndex, currentTime: currentTime, planURL: plan?.url,
            onRetry: { [weak self] ep, pos in
                guard let self, !self.closed, generation == self.playbackGeneration else { return }
                await self.beginPlayback(episodeIndex: ep, seekTo: pos, recovering: true)
            },
            onExceeded: { [weak self] msg, resolvedCode in
                self?.playIntent = false; self?.rawBuffering = false; self?.bufferingDebounceTask?.cancel(); self?.bufferingDebounceTask = nil; self?.observerManager.release(); self?.player?.pause(); self?.isPlaying = false; self?.isBuffering = false; self?.isLoading = false; self?.isSeamlessTransitioning = false; self?.visibilityCoordinator.cancelSeamlessTimeout(); self?.errorCode = resolvedCode; self?.errorMessage = msg
            }
        )
    }

    func requestRecovery(reason: String, code: String = "", error: Error? = nil) {
        handlePlaybackError(error: error ?? NSError(domain: "THLRedLook.Player", code: -1, userInfo: [NSLocalizedDescriptionKey: reason]), code: code)
    }
    func startPlaybackWithItem(item: AVPlayerItem, seekTo: Double) {
        observerManager.release()
        if pipCoordinator.canReplaceContentInActivePiP,
           let replacedPlayer = pipCoordinator.replaceActivePiPContent(
               with: item,
               drama: drama,
               episodeIndex: currentEpisodeIndex,
               allEpisodes: allEpisodes,
               position: seekTo,
               playbackPlan: plan
           ) {
            self.player = replacedPlayer
            setupObserver(av: replacedPlayer, item: item, seekTo: seekTo)
            return
        }
        let av = player ?? AVPlayer(playerItem: item)
        pipCoordinator.registerActiveAudioPlayer(av)
        if player != nil { av.pause(); av.rate = 0; av.replaceCurrentItem(with: item) }
        else { av.automaticallyWaitsToMinimizeStalling = true; player = av }
        setupObserver(av: av, item: item, seekTo: seekTo)
    }
    private func startPlaybackWithPlayer(_ cachedPlayer: AVPlayer, seekTo: Double, alreadyPrerolled: Bool = false) {
        observerManager.release()
        if pipCoordinator.canReplaceContentInActivePiP,
           let item = cachedPlayer.currentItem {
            let oldPlayer = self.player
            if let oldPlayer, oldPlayer !== TVPictureInPictureCoordinator.shared.activePlayer, oldPlayer !== cachedPlayer {
                oldPlayer.pause()
                oldPlayer.replaceCurrentItem(with: nil)
            }
            if let replacedPlayer = pipCoordinator.replaceActivePiPContent(
                with: item,
                replacingCandidatePlayer: cachedPlayer,
                drama: drama,
                episodeIndex: currentEpisodeIndex,
                allEpisodes: allEpisodes,
                position: seekTo,
                playbackPlan: plan
            ), let replacedItem = replacedPlayer.currentItem {
                self.player = replacedPlayer
                setupObserver(av: replacedPlayer, item: replacedItem, seekTo: seekTo, alreadyPrerolled: false)
                return
            }
        }
        let oldPlayer = self.player
        if let oldPlayer, oldPlayer !== cachedPlayer {
            oldPlayer.pause()
            oldPlayer.replaceCurrentItem(with: nil)
        }
        pipCoordinator.registerActiveAudioPlayer(cachedPlayer)
        cachedPlayer.isMuted = false
        cachedPlayer.volume = 1.0
        cachedPlayer.automaticallyWaitsToMinimizeStalling = true
        self.player = cachedPlayer
        if let item = cachedPlayer.currentItem {
            setupObserver(av: cachedPlayer, item: item, seekTo: seekTo, alreadyPrerolled: alreadyPrerolled)
        }
    }

    private func setupObserver(av: AVPlayer, item: AVPlayerItem, seekTo: Double, alreadyPrerolled: Bool = false) {
        let generation = playbackGeneration
        observerManager.attach(
            to: av, item: item, seekTo: seekTo, playbackRate: playbackRate, isFeedMode: isFeedMode,
            shouldPlay: { [weak self] in self?.playIntent == true && self?.isSceneActive == true && self?.isSeeking == false },
            onPlayingChanged: { [weak self] playing in
                guard let self else { return }
                self.isPlaying = playing && self.playIntent && self.isSceneActive
                if self.isPlaying {
                    self.isLoading = false
                    self.isSeamlessTransitioning = false
                    self.rawBuffering = false
                    self.bufferingDebounceTask?.cancel()
                    self.bufferingDebounceTask = nil
                    self.isBuffering = false
                }
                self.samplePlaybackClock()
                self.danmakuManager.updateActiveDanmakus(currentTime: self.currentTime, duration: self.duration, plan: self.plan)
            },
            onBufferingChanged: { [weak self] buffering in
                guard let self else { return }
                self.applyObservedBuffering(buffering)
            },
            onReadyToPlay: { [weak self] dur, quality in
                guard let self else { return }
                self.errorMessage = nil; self.errorCode = nil; self.duration = dur
                if quality > 0 { self.selectedQuality = quality }
                self.visibilityCoordinator.cancelSeamlessTimeout()
                self.isLoading = false; self.isSeamlessTransitioning = false
                if self.playIntent && self.isSceneActive {
                    let startPlay = {
                        self.resumePlayerImmediately(av)
                    }
                    if !alreadyPrerolled && av.status == .readyToPlay && av.rate == 0 && self.playbackRate > 0 {
                        av.preroll(atRate: self.playbackRate) { [weak self, weak av] _ in Task { @MainActor in
                            guard let self, let av, !self.closed, self.player === av, self.playIntent, self.isSceneActive, generation == self.playbackGeneration else { return }
                            startPlay()
                        } }
                    } else { startPlay() }
                }
            },
            onTimeUpdated: { [weak self] sec in
                guard let self, !self.isSeeking else { return }
                self.recoveryCoordinator.recordAdvance(sec - self.currentTime, playing: self.playIntent && self.isSceneActive && av.timeControlStatus == .playing)
                self.currentTime = sec
                if self.isLoading { self.isLoading = false }
                let rem = self.duration - sec
                if !self.pipCoordinator.isPiPActive && !self.pipCoordinator.isStartingPiP,
                   sec >= 1.5 && rem > 0, let nextNumber = self.adjacentEpisodeNumber(offset: 1) {
                    self.prefetchCoordinator.prefetchNextEpisode(
                        nextEpisodeNumber: nextNumber,
                        allEpisodes: self.allEpisodes,
                        drama: self.drama,
                        requestedQuality: self.requestedQuality,
                        playbackRate: self.playbackRate,
                        generation: generation
                    )
                }
                self.danmakuManager.updateActiveDanmakus(currentTime: self.currentTime, duration: self.duration, plan: self.plan)
            },
            onItemEnded: { [weak self] in Task { @MainActor in
                guard let self, !self.closed, generation == self.playbackGeneration else { return }
                await self.handlePlayEnded()
            } },
            onError: { [weak self] error in self?.handlePlaybackError(error: error) }
        )
        resetControlsHideTimer()
    }

    private func resumePlayerImmediately(_ av: AVPlayer) {
        let targetRate: Float = playbackRate > 0 ? playbackRate : 1.0
        av.playImmediately(atRate: targetRate)
    }

    func applyObservedBuffering(_ buffering: Bool, debounceNanoseconds: UInt64 = 450_000_000) {
        rawBuffering = buffering
        let active = buffering && playIntent && isSceneActive && !isSeamlessTransitioning && !isLoading
        guard active else {
            bufferingDebounceTask?.cancel()
            bufferingDebounceTask = nil
            if isBuffering { isBuffering = false }
            return
        }
        guard !isBuffering, bufferingDebounceTask == nil else { return }
        let generation = playbackGeneration
        bufferingDebounceTask = Task { [weak self] in
            if debounceNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: debounceNanoseconds)
            }
            guard let self else { return }
            self.bufferingDebounceTask = nil
            guard !Task.isCancelled, !self.closed,
                  generation == self.playbackGeneration,
                  self.rawBuffering, self.playIntent, self.isSceneActive,
                  !self.isSeamlessTransitioning, !self.isLoading else { return }
            self.isBuffering = true
        }
    }

    public func togglePlayPause() {
        let now = Date()
        guard now.timeIntervalSince(lastTogglePlayPauseTime) > 0.3 else { return }
        lastTogglePlayPauseTime = now
        guard let p = player else { return }
        if playIntent {
            playIntent = false; rawBuffering = false; bufferingDebounceTask?.cancel(); bufferingDebounceTask = nil
            p.pause(); isPlaying = false; isBuffering = false
            saveCurrentProgress(force: true)
        } else {
            isSceneActive = true; playIntent = true
            rawBuffering = false; bufferingDebounceTask?.cancel(); bufferingDebounceTask = nil; isBuffering = false
            if reachedEnd { reachedEnd = false; seek(to: 0) }
            resumePlayerImmediately(p)
            if !remoteCoordinator.isAudioSessionConfigured {
                let generation = playbackGeneration
                Task { [weak self, weak p] in
                    guard let self, let p else { return }
                    await self.remoteCoordinator.configureAudioSession()
                    guard !self.closed, self.playIntent, self.player === p, self.isSceneActive, generation == self.playbackGeneration else { return }
                    self.resumePlayerImmediately(p)
                }
            }
        }
        samplePlaybackClock()
        danmakuManager.updateActiveDanmakus(currentTime: currentTime, duration: duration, plan: plan)
        if isControlsVisible { resetControlsHideTimer() }
    }

    public func seekBy(seconds: Double) {
        showControls()
        seek(to: max(0, min(currentTime + seconds, duration)))
    }
    public func seekDirectly(by seconds: Double) { seek(to: max(0, min(currentTime + seconds, duration))) }
    public func seekTo(target: Double) {
        guard !isLoading, target.isFinite, duration > 0 else { return }
        seek(to: max(0, min(target, duration)))
    }
    public func setDanmakuFontSize(_ size: CGFloat) { danmakuManager.setFontSize(size) }
    public func setDanmakuOpacity(_ op: Double) { danmakuManager.setOpacity(op) }
    public func setDanmakuLaneCount(_ lanes: Int) { danmakuManager.setLaneCount(lanes) }

    private func seek(to target: Double) {
        seekCoordinator.seek(
            to: target,
            player: player,
            duration: duration,
            generation: playbackGeneration,
            onStart: { [weak self] clamped in
                guard let self else { return }
                self.currentTime = clamped
                self.danmakuManager.updateActiveDanmakus(currentTime: self.currentTime, duration: self.duration, plan: self.plan)
            },
            onComplete: { [weak self] gen, _ in
                guard let self, !self.closed, gen == self.playbackGeneration else { return }
                self.samplePlaybackClock()
                self.saveCurrentProgress(force: false)
                self.danmakuManager.updateActiveDanmakus(currentTime: self.currentTime, duration: self.duration, plan: self.plan)
            }
        )
    }

    public func setRate(_ rate: Float) {
        guard rate.isFinite, rate >= 0.25, rate <= 3 else { return }
        samplePlaybackClock(); playbackRate = rate
        if isPlaying { player?.rate = rate }
        danmakuManager.updateActiveDanmakus(currentTime: currentTime, duration: duration, plan: plan)
        showControls()
    }

    public func changeQuality(_ q: Int) async {
        guard qualityOptions.contains(q), q != requestedQuality else { return }
        samplePlaybackClock(); requestedQuality = q
        await beginPlayback(episodeIndex: currentEpisodeIndex, seekTo: currentTime, recovering: false, preserveIntent: true)
    }
    public func nextEpisode() async { if let n = adjacentEpisodeNumber(offset: 1) { await preparePlayback(episodeIndex: n, seekTo: 0) } }
    public func previousEpisode() async { if let p = adjacentEpisodeNumber(offset: -1) { await preparePlayback(episodeIndex: p, seekTo: 0) } }
    public func adjacentEpisodeNumber(offset: Int) -> Int? {
        if let idx = allEpisodes.firstIndex(where: { $0.number == currentEpisodeIndex }) {
            let targetIdx = idx + offset
            return allEpisodes.indices.contains(targetIdx) ? allEpisodes[targetIdx].number : nil
        }
        return allEpisodes.first(where: { $0.number == currentEpisodeIndex + offset })?.number
    }

    public func prepareForSeamlessTransition() {
        guard let currentPlayer = player, currentPlayer.currentItem != nil else { return }
        NotificationCenter.default.post(name: AVPlayerContainerView.willTransitionNotification, object: currentPlayer)
        visibilityCoordinator.advanceTransitionEpoch()
        isSeamlessTransitioning = true
        visibilityCoordinator.scheduleSeamlessTimeout { [weak self] in
            if let self, !self.closed { self.isSeamlessTransitioning = false }
        }
    }

    public func cancelPreparedTransition() {
        visibilityCoordinator.cancelSeamlessTimeout()
        isSeamlessTransitioning = false
        NotificationCenter.default.post(name: AVPlayerContainerView.didCancelTransitionNotification, object: player)
    }
    public func selectEpisode(number: Int) async {
        isEpisodeDrawerVisible = false
        guard number != currentEpisodeIndex else { return }
        await preparePlayback(episodeIndex: number, seekTo: 0)
    }

    public func setSceneActive(_ active: Bool) {
        guard active != isSceneActive, !closed else { return }
        isSceneActive = active
        if active {
            Task { await remoteCoordinator.configureAudioSession(force: true) }
            if resumeAfterInterruption {
                resumeAfterInterruption = false; playIntent = true
                rawBuffering = false; bufferingDebounceTask?.cancel(); bufferingDebounceTask = nil; isBuffering = false
                if let p = player { resumePlayerImmediately(p) }
            }
        } else {
            if pipCoordinator.isPiPActive || pipCoordinator.isStartingPiP {
                saveCurrentProgress(force: true)
                samplePlaybackClock()
                danmakuManager.updateActiveDanmakus(currentTime: currentTime, duration: duration, plan: plan)
                return
            }
            resumeAfterInterruption = playIntent; playIntent = false
            rawBuffering = false; bufferingDebounceTask?.cancel(); bufferingDebounceTask = nil
            player?.pause(); isPlaying = false; isBuffering = false
            saveCurrentProgress(force: true)
        }
        samplePlaybackClock()
        danmakuManager.updateActiveDanmakus(currentTime: currentTime, duration: duration, plan: plan)
    }

    private func samplePlaybackClock() {
        guard !isSeeking, let sec = player?.currentTime().seconds, sec.isFinite else { return }
        currentTime = max(0, sec)
    }

    public func showControls() {
        visibilityCoordinator.showControls(keepControlsVisible: keepControlsVisible) { [weak self] in
            guard let self else { return false }
            return self.isPlaying && !self.isAnyDrawerVisible
        }
    }
    public func hideControls() { visibilityCoordinator.hideControls() }
    private func resetControlsHideTimer() {
        visibilityCoordinator.resetControlsHideTimer(keepControlsVisible: keepControlsVisible) { [weak self] in
            guard let self else { return false }
            return self.isPlaying && !self.isAnyDrawerVisible
        }
    }

    private func handlePlayEnded() async {
        guard !closed, !reachedEnd else { return }
        if pipCoordinator.isPiPActive || pipCoordinator.isStartingPiP {
            reachedEnd = true
            return
        }
        reachedEnd = true
        currentTime = duration
        if adjacentEpisodeNumber(offset: 1) != nil {
            await nextEpisode()
        } else if isFeedMode, let onFeedEndReached {
            onFeedEndReached()
        } else {
            saveCurrentProgress(force: true)
            reachedEnd = true; playIntent = false; resumeAfterInterruption = false
            player?.pause(); isPlaying = false
            danmakuManager.updateActiveDanmakus(currentTime: currentTime, duration: duration, plan: plan)
            showControls()
        }
    }

    public func saveCurrentProgress(force: Bool = false) {
        guard !isLoading, player?.currentItem?.status == .readyToPlay else { return }
        guard force || isPlaying else { return }
        samplePlaybackClock()
        progressTracker.recordProgress(drama: drama, episode: currentEpisodeIndex, position: currentTime, duration: duration, danmakuId: plan?.danmakuId, force: force)
    }

    public func showToast(_ message: String) {
        visibilityCoordinator.showToast(message)
    }
}
