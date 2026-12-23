import SwiftUI
import Kingfisher

public struct DramaDetailView: View {
    @ObservedObject private var accountLibrary = HongguoAccountModel.shared
    @StateObject private var viewModel: DetailViewModel
    @Environment(\.presentationMode) var presentationMode

    @State private var playingEpisodeIndex: Int?
    @State private var hasAppeared = false
    @State private var didLoadDetail = false
    @State private var playerDismissedAt = Date.distantPast
    @State private var returningEpisode: Int?
    @State private var selectedEpisodeNumber: Int = 1
    @State private var resumePosition: Double = 0
    @State private var isDescriptionExpanded: Bool = false
    @State private var showingDownloadSuccess: Bool = false
    @State private var appearAnimation: Bool = false
    @State private var showingAnchorDetail: Bool = false
    @State private var currentAnchor: Anchor? = nil
    @FocusState private var focusedTarget: DetailFocus?

    public var onDismiss: (() -> Void)? = nil

    public init(drama: Drama, onDismiss: (() -> Void)? = nil) {
        _viewModel = StateObject(wrappedValue: DetailViewModel(drama: drama))
        self.onDismiss = onDismiss
    }

    private var currentDrama: Drama {
        viewModel.detail?.drama ?? viewModel.drama
    }

    private var normalizedCoverURL: URL? {
        guard ProcessInfo.processInfo.environment["DISABLE_REMOTE_IMAGES"] != "1" else { return nil }
        var str = currentDrama.cover.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !str.isEmpty else { return nil }
        if str.hasPrefix("//") {
            str = "https:" + str
        }
        return URL(string: str)
    }

    public var body: some View {
        detailBody.onChange(of: accountLibrary.libraryVersion) { _, _ in viewModel.refreshWatchHistory() }.overlay(alignment: .top) {
            if let error = accountLibrary.libraryWriteError {
                Text(error)
                    .font(.system(size: 29))
                    .foregroundStyle(TVColors.orange)
                    .padding(24)
                    .background(TVColors.surfaceCard.opacity(0.95))
                    .cornerRadius(16)
            }
        }
    }

    private var detailBody: some View {
        ZStack {
            // 背景沉浸式氛围底色（跟随深浅双色板）
            GeometryReader { geo in
                ZStack {
                    TVColors.background

                    LinearGradient(
                        colors: [TVColors.detailTopGradient, TVColors.background],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    if let url = normalizedCoverURL {
                        KFImage(url)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                            .blur(radius: 50)
                            .opacity(appearAnimation ? 0.16 : 0.0)
                            .animation(.easeOut(duration: 0.6), value: appearAnimation)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
            }
            .ignoresSafeArea()

            ScrollViewReader { scrollProxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        // 剧集头部资料区
                        DramaDetailInfoCard(
                            drama: currentDrama,
                            appearAnimation: appearAnimation,
                            isDescriptionExpanded: $isDescriptionExpanded
                        )

                        DramaDetailActionBar(
                            viewModel: viewModel,
                            accountLibrary: accountLibrary,
                            detail: viewModel.detail,
                            appearAnimation: appearAnimation,
                            focusedTarget: $focusedTarget,
                            selectedEpisodeNumber: $selectedEpisodeNumber,
                            resumePosition: $resumePosition,
                            playingEpisodeIndex: $playingEpisodeIndex,
                            showingDownloadSuccess: $showingDownloadSuccess,
                            onShowAnchor: {
                                Task {
                                    let anchors = await AnchorService.shared.fetchAnchors(for: currentDrama)
                                    if let first = anchors.first {
                                        currentAnchor = first
                                        showingAnchorDetail = true
                                    }
                                }
                            },
                            scrollProxy: scrollProxy,
                            onFocus: { target in
                                focus(target, with: scrollProxy)
                            }
                        )
                        .padding(.top, 16)

                        if let detail = viewModel.detail {
                            // 紧凑型季度选择行（若有多季才显示，绝不显示标题，包含小海报与明确季数标识，绝不挤压下方选集）
                            if viewModel.seasonItems.count > 1 {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 20) {
                                        ForEach(Array(viewModel.seasonItems.enumerated()), id: \.element.id) { index, item in
                                            TVSeasonCapsuleCard(
                                                item: item,
                                                isExternalFocused: focusedTarget == .season(index),
                                                onUpCommand: {

                                                    focus(viewModel.isUpcoming ? .reserve : .play, with: scrollProxy)
                                                },
                                                onDownCommand: {

                                                    if detail.episodeChunks.count > 1 {
                                                        focus(.chunk(viewModel.selectedChunkIndex), with: scrollProxy)
                                                    } else if let firstEp = detail.episodes.first {
                                                        focus(.episode(firstEp.number), with: scrollProxy)
                                                    }
                                                }
                                            ) {
                                                if !item.isCurrent {
                                                    Task {
                                                        focus(.season(index), with: scrollProxy)
                                                        await viewModel.switchToDrama(item.drama)
                                                        if let entry = viewModel.lastWatchEntry {
                                                            selectedEpisodeNumber = entry.episode
                                                        } else {
                                                            selectedEpisodeNumber = 1
                                                        }
                                                    }
                                                }
                                            }
                                            .focused($focusedTarget, equals: .season(index))
                                            .id("season_card_\(index)")
                                            .accessibilityIdentifier("detail.season.\(index)")
                                        }
                                    }
                                    .padding(.vertical, 10)
                                    .padding(.horizontal, 8)
                                }
                            }

                            Divider()
                                .padding(.vertical, 4)

                            if detail.episodes.isEmpty && (detail.drama.releaseStatus == "upcoming" || !detail.drama.onlineDate.isEmpty) {
                                let subscribed = accountLibrary.socialState(detail.drama)?.onlineSubscribed ?? false
                                VStack(alignment: .leading, spacing: 18) {
                                    HStack(spacing: 16) {
                                        Image(systemName: subscribed ? "bell.badge.fill" : "calendar.badge.clock")
                                            .font(.system(size: 36))
                                            .foregroundColor(TVColors.primary)
                                        VStack(alignment: .leading, spacing: 6) {
                                            Text("待上线 · 敬请期待")
                                                .font(.title2.bold())
                                                .foregroundColor(TVColors.textPrimary)
                                            Text("当前剧集尚未正式上线，暂无可播放正片。点击上方「\(subscribed ? "已预约" : "立即预约")」关注开播动态。")
                                                .font(.callout)
                                                .foregroundColor(TVColors.secondary)
                                        }
                                    }
                                    HStack(spacing: 24) {
                                        if !detail.drama.onlineDate.isEmpty {
                                            Label("预计上线：\(detail.drama.onlineDate)", systemImage: "clock")
                                                .font(.callout)
                                                .foregroundColor(TVColors.textPrimary)
                                        }
                                        if !detail.drama.heat.isEmpty {
                                            Label("预约热度：\(detail.drama.formattedHeat)", systemImage: "flame.fill")
                                                .font(.callout)
                                                .foregroundColor(TVColors.orange)
                                        }
                                        if accountLibrary.loggedIn {
                                            Label(subscribed ? "状态：已预约" : "状态：未预约", systemImage: subscribed ? "checkmark.circle.fill" : "bell")
                                                .font(.callout)
                                                .foregroundColor(subscribed ? TVColors.green : TVColors.secondary)
                                        }
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(28)
                                .background(
                                    RoundedRectangle(cornerRadius: 20)
                                        .fill(TVColors.detailCardBg)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 20)
                                                .stroke(TVColors.borderMedium, lineWidth: 1)
                                        )
                                )
                                .accessibilityIdentifier("detail.upcomingCard")
                            } else {
                            // 选集区
                            VStack(alignment: .leading, spacing: 24) {
                                Text("选集播放")
                                    .font(.title2)
                                    .bold()

                                // 分组 Tab (1-50, 51-100)（增加上侧、左侧、右侧间距，保证焦点段完整激活）
                                if detail.episodeChunks.count > 1 {
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 24) {
                                            ForEach(Array(detail.episodeChunks.enumerated()), id: \.offset) { index, chunk in
                                                TVCapsuleButton(
                                                    title: chunk.title,
                                                    isSelected: viewModel.selectedChunkIndex == index,
                                                    isExternalFocused: focusedTarget == .chunk(index),
                                                    onUpCommand: {

                                                        if viewModel.seasonItems.count > 1 {
                                                            focus(.season(viewModel.seasonItems.firstIndex(where: { $0.isCurrent }) ?? 0), with: scrollProxy)
                                                        } else {
                                                            focus(.play, with: scrollProxy)
                                                        }
                                                    },
                                                    onDownCommand: {

                                                        if !detail.episodeChunks.isEmpty && viewModel.selectedChunkIndex < detail.episodeChunks.count {
                                                            let currentChunk = detail.episodeChunks[viewModel.selectedChunkIndex]
                                                            if let firstEp = currentChunk.episodes.first {
                                                                focus(.episode(firstEp.number), with: scrollProxy)
                                                            }
                                                        }
                                                    }
                                                ) {
                                                    viewModel.selectedChunkIndex = index
                                                }
                                                .focused($focusedTarget, equals: .chunk(index))
                                                .id("detail_chunk_\(index)")
                                                .accessibilityIdentifier("detail.chunk.\(index)")
                                            }
                                        }
                                        .padding(.top, 14)
                                        .padding(.bottom, 14)
                                        .padding(.leading, 12)
                                        .padding(.trailing, 24)
                                    }
                                }

                                // 当前组内的集数列表网格
                                if !detail.episodeChunks.isEmpty && viewModel.selectedChunkIndex < detail.episodeChunks.count {
                                    let currentChunk = detail.episodeChunks[viewModel.selectedChunkIndex]
                                    DramaDetailEpisodeGrid(
                                        currentChunk: currentChunk,
                                        selectedEpisodeNumber: selectedEpisodeNumber,
                                        lastWatchEpisode: viewModel.lastWatchEntry?.episode,
                                        focusedTarget: $focusedTarget,
                                        onUpFallback: { ep in
                                            if detail.episodeChunks.count > 1 {
                                                focus(.chunk(viewModel.selectedChunkIndex), with: scrollProxy)
                                            } else if viewModel.seasonItems.count > 1 {
                                                focus(.season(viewModel.seasonItems.firstIndex(where: { $0.isCurrent }) ?? 0), with: scrollProxy)
                                            } else {
                                                focus(.play, with: scrollProxy)
                                            }
                                        },
                                        onSelectEpisode: { ep in
                                            selectedEpisodeNumber = ep.number
                                            resumePosition = (viewModel.lastWatchEntry?.episode == ep.number) ? (viewModel.lastWatchEntry?.position ?? 0) : 0
                                            playingEpisodeIndex = ep.number
                                        }
                                    )
                                }
                            }
                            }
                        } else if viewModel.isLoading {
                            VStack(alignment: .leading, spacing: 20) {
                                Text("选集播放")
                                    .font(.title2)
                                    .bold()
                                    .foregroundColor(TVColors.textSecondary)

                                HStack(spacing: 16) {
                                    ForEach(1...8, id: \.self) { idx in
                                        RoundedRectangle(cornerRadius: 12)
                                            .fill(TVColors.subtleSurfaceHigh)
                                            .frame(width: 86, height: 64)
                                            .overlay(
                                                Text("\(idx)")
                                                    .font(.system(size: 18, weight: .semibold))
                                                    .foregroundColor(TVColors.textMuted)
                                            )
                                    }
                                }
                                .padding(.top, 6)
                            }
                            .padding(.top, 12)
                        }
                    }
                    .padding(.horizontal, 48)
                    .padding(.top, 16)
                    .padding(.bottom, 48)
                }
                .onChange(of: returningEpisode) { _, number in
                    guard let number else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        focus(.episode(number), with: scrollProxy)
                    }
                }
                .onChange(of: viewModel.detail != nil) { hasDetail in
                    if hasDetail {
                        withAnimation(.easeInOut(duration: 0.35)) {}
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            focus(viewModel.isUpcoming ? .reserve : .play, with: scrollProxy)
                        }
                    }
                }
                .defaultFocus($focusedTarget, .play)
                .onAppear {
                    withAnimation(.spring(response: 0.52, dampingFraction: 0.75)) {
                        appearAnimation = true
                    }
                    guard !hasAppeared else { return }
                    hasAppeared = true
                    if let entry = viewModel.lastWatchEntry {
                        selectedEpisodeNumber = entry.episode
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        focus(viewModel.isUpcoming ? .reserve : .play, with: scrollProxy)
                    }
                }
            }
        }
        .task {
            guard !didLoadDetail else { return }
            didLoadDetail = true
            await viewModel.loadDetail()
            if let entry = viewModel.lastWatchEntry {
                selectedEpisodeNumber = entry.episode
            }
            #if DEBUG
            if CommandLine.arguments.contains("anchor") || ProcessInfo.processInfo.environment["TEST_PAGE"] == "anchor" {
                let anchors = await AnchorService.shared.fetchAnchors(for: currentDrama)
                if let first = anchors.first {
                    currentAnchor = first
                    showingAnchorDetail = true
                }
            }
            #endif
        }
        .onChange(of: viewModel.lastWatchEntry?.episode) { newEp in
            if let ep = newEp {
                selectedEpisodeNumber = ep
            }
        }
        .fullScreenCover(item: Binding<EpisodeWrapper?>(
            get: { playingEpisodeIndex != nil ? EpisodeWrapper(index: playingEpisodeIndex!) : nil },
            set: { playingEpisodeIndex = $0?.index }
        ), onDismiss: {
            viewModel.refreshWatchHistory()
            let number = viewModel.lastWatchEntry?.episode ?? selectedEpisodeNumber
            selectedEpisodeNumber = number
            if let detail = viewModel.detail,
               let chunk = detail.episodeChunks.firstIndex(where: { $0.episodes.contains(where: { $0.number == number }) }) {
                viewModel.selectedChunkIndex = chunk
            }
            returningEpisode = nil
            DispatchQueue.main.async { returningEpisode = number }
        }) { wrapper in
            let sessionFallback = TVPictureInPictureCoordinator.shared.currentSession
            let resolvedDrama = viewModel.detail?.drama ?? currentDrama
            let resolvedEpisodes = viewModel.detail?.episodes ?? (sessionFallback?.drama.id == currentDrama.id ? (sessionFallback?.allEpisodes ?? []) : [])
            if !resolvedEpisodes.isEmpty {
                TVPlayerView(
                    drama: resolvedDrama,
                    episodes: resolvedEpisodes,
                    initialEpisodeIndex: wrapper.index,
                    initialPosition: resumePosition,
                    onDismiss: {
                        playerDismissedAt = Date()
                        playingEpisodeIndex = nil
                        viewModel.refreshWatchHistory()
                        if let entry = viewModel.lastWatchEntry {
                            selectedEpisodeNumber = entry.episode
                        }
                    },
                    onSwitchSeason: { newDrama in
                        playingEpisodeIndex = nil
                        Task {
                            await viewModel.switchToDrama(newDrama)
                            if let entry = viewModel.lastWatchEntry {
                                selectedEpisodeNumber = entry.episode
                            } else {
                                selectedEpisodeNumber = 1
                            }
                        }
                    }
                )
            }
        }
        .onReceive(TVPictureInPictureCoordinator.shared.$shouldRestoreFullScreen) { shouldRestore in
            guard shouldRestore,
                  !showingAnchorDetail,
                  !viewModel.needsLoginForReserve,
                  playingEpisodeIndex == nil,
                  let session = TVPictureInPictureCoordinator.shared.currentSession,
                  !TVPictureInPictureCoordinator.shared.hasForegroundPresentation(forDramaId: session.drama.id) else { return }
            if session.drama.id == viewModel.drama.id {
                NSLog("🎯 [DramaDetailView] 接管画中画恢复全屏: drama='%@', episode=%d", session.drama.title, session.episodeIndex)
                TVPictureInPictureCoordinator.shared.markRestoreHandled()
                self.selectedEpisodeNumber = session.episodeIndex
                self.resumePosition = session.currentPosition
                self.playingEpisodeIndex = session.episodeIndex
            }
        }
        .overlay(alignment: .bottom) {
            if showingDownloadSuccess {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 24))
                        .foregroundColor(TVColors.green)
                    Text("全剧集已安排后台下载，您可在「下载」标签页查看。")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundColor(TVColors.textPrimary)
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 18)
                .background(
                    Capsule()
                        .fill(TVColors.detailCardBg.opacity(0.95))
                        .overlay(Capsule().stroke(TVColors.borderMedium, lineWidth: 1))
                        .shadow(color: TVColors.cardShadow, radius: 10, y: 5)
                )
                .padding(.bottom, 60)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .onAppear {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                        withAnimation(.easeOut) {
                            showingDownloadSuccess = false
                        }
                    }
                }
            } else if let reserveMsg = viewModel.reserveMessage {
                HStack(spacing: 12) {
                    Image(systemName: reserveMsg.contains("失败") ? "exclamationmark.triangle.fill" : "bell.badge.fill")
                        .font(.system(size: 24))
                        .foregroundColor(reserveMsg.contains("失败") ? TVColors.orange : TVColors.green)
                    Text(reserveMsg)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundColor(TVColors.textPrimary)
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 18)
                .background(
                    Capsule()
                        .fill(TVColors.detailCardBg.opacity(0.95))
                        .overlay(Capsule().stroke(TVColors.borderMedium, lineWidth: 1))
                        .shadow(color: TVColors.cardShadow, radius: 10, y: 5)
                )
                .padding(.bottom, 60)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .onAppear {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                        withAnimation(.easeOut) {
                            viewModel.reserveMessage = nil
                        }
                    }
                }
            }
        }
        .background {
            TVColors.clear
                .fullScreenCover(isPresented: $viewModel.needsLoginForReserve, onDismiss: {
                    if accountLibrary.loggedIn {
                        Task { try? await accountLibrary.loadSocial(currentDrama) }
                    }
                }) {
                    TVLoginOptionsView()
                }
        }
        .background {
            TVColors.clear
                .fullScreenCover(isPresented: $showingAnchorDetail) {
                    if let anchor = currentAnchor {
                        AnchorDetailView(anchor: anchor, relatedDrama: currentDrama)
                    }
                }
        }
        .onReceive(SettingsNavigationCoordinator.shared.$latestRequest) { request in
            guard request != nil else { return }
            playingEpisodeIndex = nil
            if let onDismiss = onDismiss {
                onDismiss()
            } else {
                presentationMode.wrappedValue.dismiss()
            }
        }
        .onExitCommand {
            guard playingEpisodeIndex == nil, Date().timeIntervalSince(playerDismissedAt) > 0.5 else { return }
            if let onDismiss = onDismiss {
                onDismiss()
            } else {
                presentationMode.wrappedValue.dismiss()
            }
        }
    }

    private func focus(_ target: DetailFocus, with proxy: ScrollViewProxy) {
        let identifier: String
        switch target {
        case .play: identifier = "detail_play"
        case .reserve: identifier = "detail_reserve"
        case .favorite: identifier = "detail_favorite"
        case .anchor: identifier = "detail_anchor"
        case .followState: identifier = "detail_follow_state"
        case .download: identifier = "detail_download"
        case .season(let index): identifier = "season_card_\(index)"
        case .chunk(let index): identifier = "detail_chunk_\(index)"
        case .episode(let number): identifier = "detail_episode_\(number)"
        }
        focusedTarget = nil
        proxy.scrollTo(identifier, anchor: .center)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { focusedTarget = target }
    }
}

#Preview {
    DramaDetailView(
        drama: Drama(
            id: "drama_1",
            title: "都市之逆天神豪",
            cover: "",
            episodes: 80,
            tags: ["神豪", "爽文", "都市"]
        )
    )
    .background(TVColors.background)
}
