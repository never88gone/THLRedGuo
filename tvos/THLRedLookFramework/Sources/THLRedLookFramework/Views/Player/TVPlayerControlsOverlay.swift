import SwiftUI

public struct TVPlayerControlsOverlay: View {
    @ObservedObject var viewModel: PlayerViewModel
    public var forceFocusPlayButton: Bool = false
    public var feedActions: TVVideoFeedActions?
    public let onDismiss: () -> Void

    @FocusState private var focusedControl: PlayerOverlayFocusTarget?

    public init(
        viewModel: PlayerViewModel,
        forceFocusPlayButton: Bool = false,
        feedActions: TVVideoFeedActions? = nil,
        onDismiss: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.forceFocusPlayButton = forceFocusPlayButton
        self.feedActions = feedActions
        self.onDismiss = onDismiss
    }

    public var body: some View {
        VStack(spacing: 0) {
            // MARK: - 顶部剧集信息条
            TVPlayerTopInfoBar(
                title: viewModel.drama.title,
                episodeText: "第 \(viewModel.currentEpisodeIndex) 集 · \(PlaybackPlan.qualityLabel(viewModel.selectedQuality))",
                episodeNumber: viewModel.currentEpisodeIndex,
                feedActions: feedActions,
                drama: viewModel.drama,
                focusedControl: $focusedControl
            )

            // 中间纯净视频画面，支持点击收起控制栏（完全透明，不产生任何可见背景色块）
            Button(action: {
                withAnimation(.easeInOut(duration: 0.2)) {
                    viewModel.hideControls()
                }
            }) {
                TVColors.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TvTransparentButtonStyle())
            .accessibilityLabel("收起控制栏")
            .accessibilityIdentifier("player.dismissControls")

            // MARK: - 底部进度条与一体化操作栏
            VStack(spacing: 24) {
                // 进度条
                HStack(spacing: 16) {
                    Text(formatTime(viewModel.currentTime))
                        .accessibilityIdentifier("player.position")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(TVColors.white)

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Rectangle()
                                .fill(TVColors.white.opacity(0.25))
                                .frame(height: 6)
                                .cornerRadius(3)

                            Rectangle()
                                .fill(TVColors.red)
                                .frame(
                                    width: viewModel.duration > 0
                                        ? geo.size.width * CGFloat(min(1.0, max(0, viewModel.currentTime / viewModel.duration)))
                                        : 0,
                                    height: 6
                                )
                                .cornerRadius(3)
                        }
                    }
                    .frame(height: 6)

                    Text(formatTime(viewModel.duration))
                        .accessibilityIdentifier("player.duration")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(TVColors.white)
                }

                // 底部两层操作栏：第一层（主播放控制） + 第二层（播放设置与增强），均整体水平居中对齐
                VStack(spacing: 14) {
                    // MARK: - 第一层：播放与选集主控制栏
                    HStack(spacing: 14) {
                        Spacer()

                        // 1. 快退10秒
                        overlayBarButton(title: "快退10秒", icon: "gobackward.10", target: .seekBackward) {
                            viewModel.seekBy(seconds: -10)
                        }
                        .onMoveCommand { dir in
                            switch dir {
                            case .up: moveUpFromMiddleControls()
                            case .down: focusedControl = .speed
                            case .left: focusedControl = .pip
                            case .right: focusedControl = .playPause
                            default: break
                            }
                        }

                        // 2. 播放/暂停（高亮核心按钮）
                        overlayBarButton(title: viewModel.wantsPlayback ? "暂停" : "播放", icon: viewModel.wantsPlayback ? "pause.fill" : "play.fill", target: .playPause, isProminent: true) {
                            NSLog("🎬 [Overlay] 点击 播放/暂停 按钮")
                            viewModel.togglePlayPause()
                        }
                        .accessibilityLabel(viewModel.wantsPlayback ? "暂停" : "播放")
                        .onMoveCommand { dir in
                            switch dir {
                            case .up: moveUpFromMiddleControls()
                            case .down: focusedControl = .speed
                            case .left: focusedControl = .seekBackward
                            case .right: focusedControl = .seekForward
                            default: break
                            }
                        }

                        // 3. 快进10秒
                        overlayBarButton(title: "快进10秒", icon: "goforward.10", target: .seekForward) {
                            viewModel.seekBy(seconds: 10)
                        }
                        .onMoveCommand { dir in
                            switch dir {
                            case .up: moveUpFromMiddleControls()
                            case .down: focusedControl = (viewModel.plan?.qualities.isEmpty == false) ? .quality : .speed
                            case .left: focusedControl = .playPause
                            case .right: focusedControl = viewModel.currentEpisodeIndex > 1 ? .prevEpisode : .episodeDrawer
                            default: break
                            }
                        }

                        // 4. 上一集
                        overlayBarButton(title: "上一集", icon: "backward.end.fill", target: .prevEpisode) {
                            Task { await viewModel.previousEpisode() }
                        }
                        .disabled(viewModel.currentEpisodeIndex <= 1)
                        .opacity(viewModel.currentEpisodeIndex <= 1 ? 0.5 : 1.0)
                        .onMoveCommand { dir in
                            switch dir {
                            case .up: moveUpFromMiddleControls()
                            case .down: focusedControl = (viewModel.plan?.qualities.isEmpty == false) ? .quality : .danmaku
                            case .left: focusedControl = .seekForward
                            case .right: focusedControl = .episodeDrawer
                            default: break
                            }
                        }

                        // 5. 选集列表
                        overlayBarButton(
                            title: "选集列表",
                            icon: "list.bullet",
                            target: .episodeDrawer
                        ) {
                            NSLog("🎬 [Overlay] 点击 选集列表 按钮")
                            viewModel.restoreFocusTarget = .episodeDrawer
                            viewModel.isEpisodeDrawerVisible = true
                        }
                        .onMoveCommand { dir in
                            switch dir {
                            case .up: moveUpFromMiddleControls()
                            case .down: focusedControl = .danmaku
                            case .left:
                                if viewModel.currentEpisodeIndex > 1 {
                                    focusedControl = .prevEpisode
                                } else {
                                    focusedControl = .seekForward
                                }
                            case .right:
                                if viewModel.currentEpisodeIndex < viewModel.allEpisodes.count {
                                    focusedControl = .nextEpisode
                                } else {
                                    focusedControl = .speed
                                }
                            default: break
                            }
                        }

                        // 6. 下一集
                        overlayBarButton(
                            title: "下一集",
                            icon: "forward.end.fill",
                            target: .nextEpisode
                        ) {
                            Task { await viewModel.nextEpisode() }
                        }
                        .disabled(viewModel.currentEpisodeIndex >= viewModel.allEpisodes.count)
                        .opacity(viewModel.currentEpisodeIndex >= viewModel.allEpisodes.count ? 0.5 : 1.0)
                        .onMoveCommand { dir in
                            switch dir {
                            case .up: moveUpFromMiddleControls()
                            case .down: focusedControl = .danmakuSettings
                            case .left: focusedControl = .episodeDrawer
                            case .right: focusedControl = .commentDrawer
                            default: break
                            }
                        }

                        // 7. 评论列表抽屉入口
                        overlayBarButton(
                            title: "评论",
                            icon: "bubble.left.and.bubble.right",
                            target: .commentDrawer
                        ) {
                            NSLog("🎬 [Overlay] 点击 评论 按钮")
                            viewModel.restoreFocusTarget = .commentDrawer
                            viewModel.isCommentDrawerVisible = true
                        }
                        .onMoveCommand { dir in
                            switch dir {
                            case .up: moveUpFromMiddleControls()
                            case .down: focusedControl = .danmakuSettings
                            case .left:
                                if viewModel.currentEpisodeIndex < viewModel.allEpisodes.count {
                                    focusedControl = .nextEpisode
                                } else {
                                    focusedControl = .episodeDrawer
                                }
                            case .right:
                                if HongguoAccountModel.shared.loggedIn {
                                    focusedControl = .like
                                } else {
                                    focusedControl = .pip
                                }
                            default: break
                            }
                        }

                        // 8. 点赞/已点赞按钮（放到底部操作区域）
                        if HongguoAccountModel.shared.loggedIn {
                            let isLiked = UserLikeStore.shared.isLiked(dramaId: viewModel.drama.id, episode: viewModel.currentEpisodeIndex)
                            overlayBarButton(
                                title: isLiked ? "已点赞" : "点赞",
                                icon: isLiked ? "heart.fill" : "heart",
                                target: .like
                            ) {
                                Task {
                                    await UserLikeStore.shared.toggleLike(drama: viewModel.drama, episode: viewModel.currentEpisodeIndex)
                                }
                            }
                            .onMoveCommand { dir in
                                switch dir {
                                case .up: moveUpFromMiddleControls()
                                case .down: focusedControl = .danmakuSettings
                                case .left: focusedControl = .commentDrawer
                                case .right: focusedControl = .pip
                                default: break
                                }
                            }
                        }

                        // 9. 画中画 (核心控制栏显眼入口)
                        overlayBarButton(
                            title: "画中画",
                            icon: "pip.enter",
                            target: .pip
                        ) {
                            viewModel.startPictureInPicture()
                        }
                        .onMoveCommand { dir in
                            switch dir {
                            case .up: moveUpFromMiddleControls()
                            case .down: focusedControl = .danmakuSettings
                            case .left:
                                if HongguoAccountModel.shared.loggedIn {
                                    focusedControl = .like
                                } else {
                                    focusedControl = .commentDrawer
                                }
                            case .right: focusedControl = .seekBackward
                            default: break
                            }
                        }

                        Spacer()
                    }
                    .frame(maxWidth: .infinity)

                    // MARK: - 第二层：播放设置与观影增强栏
                    HStack(spacing: 14) {
                        Spacer()

                        // 7. 播放倍速
                        overlayBarButton(
                            title: "\(String(format: "%.1f", viewModel.playbackRate))x 倍速",
                            icon: "speedometer",
                            target: .speed
                        ) {
                            viewModel.restoreFocusTarget = .speed
                            viewModel.isSpeedSheetVisible = true
                        }
                        .onMoveCommand { dir in
                            switch dir {
                            case .up: focusedControl = .playPause
                            case .left:
                                if viewModel.currentEpisodeIndex < viewModel.allEpisodes.count {
                                    focusedControl = .nextEpisode
                                } else {
                                    focusedControl = .episodeDrawer
                                }
                            case .right:
                                if let plan = viewModel.plan, !plan.qualities.isEmpty {
                                    focusedControl = .quality
                                } else {
                                    focusedControl = .danmaku
                                }
                            default: break
                            }
                        }

                        // 8. 分辨率 / 清晰度
                        if let plan = viewModel.plan, !plan.qualities.isEmpty {
                            overlayBarButton(
                                title: PlaybackPlan.qualityLabel(viewModel.selectedQuality),
                                icon: "sparkles.tv",
                                target: .quality
                            ) {
                                viewModel.restoreFocusTarget = .quality
                                viewModel.isQualitySheetVisible = true
                            }
                            .onMoveCommand { dir in
                                switch dir {
                                case .up: focusedControl = .seekForward
                                case .left: focusedControl = .speed
                                case .right: focusedControl = .danmaku
                                default: break
                                }
                            }
                        }

                        // 9. 弹幕快捷开关
                        overlayBarButton(
                            title: viewModel.danmakuEnabled ? "弹幕：开" : "弹幕：关",
                            icon: viewModel.danmakuEnabled ? "bubble.left.and.bubble.right.fill" : "bubble.left.and.bubble.right",
                            target: .danmaku,
                            isProminent: false
                        ) {
                            viewModel.toggleDanmaku()
                        }
                        .onMoveCommand { dir in
                            switch dir {
                            case .up: focusedControl = .episodeDrawer
                            case .left:
                                if let plan = viewModel.plan, !plan.qualities.isEmpty {
                                    focusedControl = .quality
                                } else {
                                    focusedControl = .speed
                                }
                            case .right: focusedControl = .danmakuSettings
                            default: break
                            }
                        }

                        // 10. 弹幕样式设置
                        overlayBarButton(
                            title: "弹幕样式",
                            icon: "slider.horizontal.3",
                            target: .danmakuSettings,
                            isProminent: false
                        ) {
                            viewModel.restoreFocusTarget = .danmakuSettings
                            viewModel.isDanmakuSettingsVisible = true
                        }
                        .onMoveCommand { dir in
                            switch dir {
                            case .up:
                                if HongguoAccountModel.shared.loggedIn {
                                    focusedControl = .like
                                } else {
                                    focusedControl = .pip
                                }
                            case .left: focusedControl = .danmaku
                            case .right: focusedControl = .speed
                            default: break
                            }
                        }

                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 56)
            .padding(.top, 36)
            .padding(.bottom, 44)
            .frame(maxWidth: .infinity)
            .background(
                LinearGradient(
                    colors: [TVColors.clear, TVColors.black.opacity(0.45), TVColors.black.opacity(0.92)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea(edges: [.bottom, .horizontal])
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .focusSection()
        .defaultFocus($focusedControl, .playPause)
        .onExitCommand {
            NSLog("🎬 [Overlay] 遥控器按下 Menu 键，拦截模态退出，仅收起控制栏")
            withAnimation(.easeInOut(duration: 0.2)) {
                viewModel.hideControls()
            }
        }
        .onPlayPauseCommand {
            NSLog("🎬 [Overlay] 响应遥控器 Play/Pause 按键")
            viewModel.togglePlayPause()
        }
        .onChange(of: focusedControl) { _, _ in viewModel.showControls() }
        .onAppear {
            if HongguoAccountModel.shared.loggedIn {
                Task { try? await HongguoAccountModel.shared.loadSocial(viewModel.drama) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                if let restore = viewModel.restoreFocusTarget {
                    focusedControl = restore
                    viewModel.restoreFocusTarget = nil
                } else {
                    focusedControl = .playPause
                }
            }
        }
    }

    // MARK: - 辅助组件：自适应焦点的条形按钮
    @ViewBuilder
    private func overlayBarButton(
        title: String,
        icon: String? = nil,
        target: PlayerOverlayFocusTarget,
        isProminent: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        let isFocused = (focusedControl == target)
        Button(action: action) {
            HStack(spacing: 12) {
                if let ic = icon {
                    Image(systemName: ic)
                        .font(.system(size: isProminent ? 28 : 24, weight: .bold))
                }
                if !title.isEmpty {
                    Text(title)
                        .font(.system(size: isProminent ? 26 : 22, weight: .bold))
                }
            }
            .padding(.horizontal, title.isEmpty ? 22 : (isProminent ? 32 : 26))
            .padding(.vertical, isProminent ? 18 : 15)
            .frame(minHeight: isProminent ? 72 : 62)
            .background(
                Group {
                    if isFocused || isProminent {
                        TVLiquidGlassSurface(
                            shape: RoundedRectangle(cornerRadius: 16, style: .continuous),
                            variant: isProminent ? .prominent : .focused,
                            isFocused: isFocused,
                            isSelected: isProminent
                        )
                    } else {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(TVColors.white.opacity(0.09))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(TVColors.white.opacity(0.10), lineWidth: 0.75)
                            )
                    }
                }
            )
            .foregroundColor(TVColors.pureWhite)
            .shadow(
                color: isFocused ? (isProminent ? TVColors.glassGlowFocused : TVTheme.focusedShadowColor) : .clear,
                radius: isFocused ? 14 : 0,
                x: 0,
                y: isFocused ? 4 : 0
            )
            .scaleEffect(isFocused ? TVTheme.defaultScale : 1.0)
            .animation(TVTheme.focusSpringAnimation, value: isFocused)
            .focusEffectDisabled()
        }
        .buttonStyle(TVZeroHighlightButtonStyle())
        .focused($focusedControl, equals: target)
        .accessibilityIdentifier("player.\(target)")
        .focusEffectDisabled()
    }

    private func formatTime(_ sec: Double) -> String {
        guard !sec.isNaN && sec >= 0 else { return "00:00" }
        let total = Int(sec)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    private func moveUpFromMiddleControls() {
        if feedActions != nil {
            focusedControl = .nextDrama
        }
    }
}

#Preview {
    TVPlayerControlsOverlay(
        viewModel: PlayerViewModel(
            drama: Drama(id: "1", title: "测试短剧", cover: "", episodes: 20, tags: []),
            allEpisodes: [],
            initialEpisodeIndex: 1
        ),
        onDismiss: {}
    )
    .background(TVColors.background)
}
