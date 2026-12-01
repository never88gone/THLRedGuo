import Foundation
import AVKit

@MainActor
final class PlayerPiPCoordinator {
    weak var pipController: AVPictureInPictureController?

    var isSupported: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return AVPictureInPictureController.isPictureInPictureSupported()
        #endif
    }

    var isPiPActive: Bool {
        TVPictureInPictureCoordinator.shared.isPictureInPictureActive
    }

    var isStartingPiP: Bool {
        TVPictureInPictureCoordinator.shared.isStartingPiP
    }

    var isRestoring: Bool {
        TVPictureInPictureCoordinator.shared.isRestoring
    }

    var canReplaceContentInActivePiP: Bool {
        TVPictureInPictureCoordinator.shared.canReplaceContentInActivePiP
    }

    func register(
        player: AVPlayer?,
        drama: Drama,
        currentEpisodeIndex: Int,
        allEpisodes: [Episode],
        currentTime: Double,
        plan: PlaybackPlan?
    ) {
        if let controller = pipController, let p = player {
            TVPictureInPictureCoordinator.shared.register(
                controller: controller,
                player: p,
                drama: drama,
                currentEpisodeIndex: currentEpisodeIndex,
                allEpisodes: allEpisodes,
                initialPosition: currentTime,
                playbackPlan: plan
            )
        }
    }

    func registerActiveAudioPlayer(_ player: AVPlayer) {
        TVPictureInPictureCoordinator.shared.registerActiveAudioPlayer(player)
    }

    func replaceActivePiPContent(
        with newItem: AVPlayerItem,
        replacingCandidatePlayer: AVPlayer? = nil,
        drama: Drama,
        episodeIndex: Int,
        allEpisodes: [Episode],
        position: Double,
        playbackPlan: PlaybackPlan?
    ) -> AVPlayer? {
        TVPictureInPictureCoordinator.shared.replaceActivePiPContent(
            with: newItem,
            replacingCandidatePlayer: replacingCandidatePlayer,
            drama: drama,
            episodeIndex: episodeIndex,
            allEpisodes: allEpisodes,
            position: position,
            playbackPlan: playbackPlan
        )
    }

    func checkRestorePiP(dramaId: String, requestedEpisodeIndex: Int? = nil) -> (player: AVPlayer, episode: Int, position: Double, plan: PlaybackPlan?, hasRestoreHandler: Bool)? {
        let coordinator = TVPictureInPictureCoordinator.shared
        guard (isPiPActive || isStartingPiP || coordinator.isRestoring),
              let activePipPlayer = coordinator.activePlayer,
              let session = coordinator.currentSession,
              session.drama.id == dramaId else { return nil }

        // 若并非系统画中画恢复请求，且用户在详情页显式点了另一集，则走切集停止旧小窗，而非强行切回旧集
        if !coordinator.isRestoring,
           let requestedEpisodeIndex,
           requestedEpisodeIndex != session.episodeIndex {
            return nil
        }

        let currentSeconds = CMTimeGetSeconds(activePipPlayer.currentTime())
        let position = (currentSeconds.isFinite && currentSeconds >= 0) ? currentSeconds : session.currentPosition
        let hasHandler = coordinator.hasRestoreCompletionHandler
        coordinator.beginRestoreTransfer()
        if !hasHandler {
            coordinator.stopPictureInPicture(preservePlayerForRestore: true)
        }
        return (activePipPlayer, session.episodeIndex, position, session.playbackPlan, hasHandler)
    }

    func stopCompetingPiPIfNeeded(forDramaId dramaId: String, episodeIndex: Int? = nil, activePlayerCandidate: AVPlayer? = nil) {
        TVPictureInPictureCoordinator.shared.stopIfActiveForDifferentPlayback(
            dramaId: dramaId,
            episodeIndex: episodeIndex,
            activePlayerCandidate: activePlayerCandidate
        )
    }

    func unregister() {
        TVPictureInPictureCoordinator.shared.unregisterPlaybackContext()
    }
}
