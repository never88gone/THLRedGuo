import SwiftUI

public struct TVPlayerTopInfoBar: View {
    public let title: String
    public let episodeText: String
    public let episodeNumber: Int
    public let feedActions: TVVideoFeedActions?
    public let drama: Drama
    @FocusState.Binding public var focusedControl: PlayerOverlayFocusTarget?

    public init(
        title: String,
        episodeText: String,
        episodeNumber: Int = 1,
        feedActions: TVVideoFeedActions?,
        drama: Drama,
        focusedControl: FocusState<PlayerOverlayFocusTarget?>.Binding
    ) {
        self.title = title
        self.episodeText = episodeText
        self.episodeNumber = episodeNumber
        self.feedActions = feedActions
        self.drama = drama
        self._focusedControl = focusedControl
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .accessibilityIdentifier("player.title")
                        .font(.title3)
                        .bold()
                        .foregroundColor(TVColors.pureWhite)
                        .lineLimit(1)
                    Text(episodeText)
                        .accessibilityIdentifier("player.episode")
                        .font(.subheadline)
                        .foregroundColor(TVColors.pureWhite.opacity(0.76))
                        .lineLimit(1)
                }
                .frame(maxWidth: 740, alignment: .leading)
                Spacer()
            }
            .padding(.horizontal, 56)
            .padding(.top, 42)

            if let feedActions {
                Text(feedActions.progressText)
                    .font(.system(size: 22))
                    .accessibilityIdentifier("feed.progress")
                    .padding(.horizontal, 56)
                    .padding(.top, 8)
                HStack(spacing: 18) {
                    barButton(title: "上一部", icon: "arrow.up", target: .previousDrama, action: feedActions.onPrevious)
                        .disabled(!feedActions.canGoPrevious)
                        .opacity(feedActions.canGoPrevious ? 1 : 0.45)
                    barButton(title: "下一部", icon: "arrow.down", target: .nextDrama) {
                        Task { _ = await feedActions.onNext() }
                    }
                    .disabled(!feedActions.canGoNext)
                    .opacity(feedActions.canGoNext ? 1 : 0.45)
                    barButton(title: feedActions.isFavorite ? "已收藏" : "收藏", icon: "bookmark", target: .favorite, action: feedActions.onFavorite)
                    barButton(title: "剧集详情", icon: "info.circle", target: .detail) {
                        feedActions.onDetail(drama)
                    }
                    barButton(title: "换一批", icon: "arrow.clockwise", target: .refreshFeed, action: feedActions.onRefresh)
                        .disabled(feedActions.isLoading)
                    Spacer()
                }
                .padding(.horizontal, 56)
                .padding(.top, 14)
                .onMoveCommand { direction in
                    if direction == .down { focusedControl = .playPause }
                }
                Text(feedActions.errorMessage ?? "画面模式下按上下键切换短剧，点按显示控制")
                    .font(.system(size: 22))
                    .foregroundStyle(feedActions.errorMessage == nil ? TVColors.white.opacity(0.8) : TVColors.yellow)
                    .padding(.horizontal, 56)
                    .padding(.top, 8)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(.bottom, 24)
        .background(
            LinearGradient(
                colors: [TVColors.black.opacity(0.88), TVColors.black.opacity(0.45), TVColors.clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: [.top, .horizontal])
        )
    }

    @ViewBuilder
    private func barButton(
        title: String,
        icon: String? = nil,
        target: PlayerOverlayFocusTarget,
        action: @escaping () -> Void
    ) -> some View {
        let isFocused = (focusedControl == target)
        Button(action: action) {
            HStack(spacing: 12) {
                if let ic = icon {
                    Image(systemName: ic)
                        .font(.system(size: 18, weight: .bold))
                }
                if !title.isEmpty {
                    Text(title)
                        .font(.system(size: 17, weight: .bold))
                }
            }
            .padding(.horizontal, title.isEmpty ? 20 : 28)
            .padding(.vertical, 14)
            .background(
                Group {
                    if isFocused {
                        TVLiquidGlassSurface(
                            shape: RoundedRectangle(cornerRadius: 14, style: .continuous),
                            variant: .focused,
                            isFocused: true,
                            isSelected: false
                        )
                    } else {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(TVColors.white.opacity(0.09))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(TVColors.white.opacity(0.10), lineWidth: 0.75)
                            )
                    }
                }
            )
            .foregroundColor(TVColors.pureWhite)
            .scaleEffect(isFocused ? TVTheme.defaultScale : 1.0)
            .animation(TVTheme.focusSpringAnimation, value: isFocused)
            .focusEffectDisabled()
        }
        .buttonStyle(TVZeroHighlightButtonStyle())
        .focused($focusedControl, equals: target)
        .accessibilityIdentifier("player.\(target)")
        .focusEffectDisabled()
    }
}

#Preview {
    struct PreviewWrapper: View {
        @FocusState var focusedControl: PlayerOverlayFocusTarget?
        var body: some View {
            TVPlayerTopInfoBar(
                title: "都市之至尊归来",
                episodeText: "第 1 集 / 共 80 集",
                episodeNumber: 1,
                feedActions: nil,
                drama: Drama(id: "1", title: "都市之至尊归来", cover: "", episodes: 80, tags: []),
                focusedControl: $focusedControl
            )
            .background(TVColors.background)
        }
    }
    return PreviewWrapper()
}
