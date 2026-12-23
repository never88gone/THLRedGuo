import SwiftUI

struct TVPlayerErrorOverlay: View {
    let errorMessage: String
    let isFeedMode: Bool
    let canGoNextDrama: Bool
    var showSourceResetAction: Bool = false
    let onBack: () -> Void
    let onRetry: () -> Void
    let onNextDrama: (() -> Void)?
    var onOpenSourceReset: (() -> Void)? = nil

    @FocusState private var errorFocusTarget: PlayerErrorFocusTarget?

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 48))
                .foregroundColor(TVColors.yellow)
            Text("播放失败：\(errorMessage)")
                .font(.headline)
                .multilineTextAlignment(.center)
                .foregroundColor(TVColors.white)
                .lineSpacing(6)
                .padding(.horizontal, 24)

            if showSourceResetAction {
                Text("检测到旧会话或凭证异常，建议前往「设置 → 站源管理 → 重置数据源与凭证」重建官方连接后再重试。")
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .foregroundColor(TVColors.yellow)
                    .padding(.horizontal, 24)
                    .accessibilityIdentifier("player.errorResetHint")
            }

            HStack(spacing: 24) {
                if showSourceResetAction, let onOpenSourceReset {
                    Button(action: onOpenSourceReset) {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.counterclockwise.circle.fill")
                            Text("去重置凭证")
                        }
                        .font(.system(size: 18, weight: .bold))
                        .padding(.horizontal, 28)
                        .padding(.vertical, 14)
                        .background(
                            RoundedRectangle(cornerRadius: 14)
                                .fill(errorFocusTarget == .openSourceReset ? TVTheme.primaryHover : TVTheme.primary)
                        )
                        .foregroundColor(TVColors.white)
                        .tvFocusBorder(isFocused: errorFocusTarget == .openSourceReset, cornerRadius: 14)
                    }
                    .buttonStyle(TVZeroHighlightButtonStyle())
                    .focused($errorFocusTarget, equals: .openSourceReset)
                    .accessibilityIdentifier("player.errorResetSource")
                }

                Button(action: onBack) {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.backward.circle.fill")
                        Text(isFeedMode ? "返回推荐" : "返回选集")
                    }
                    .font(.system(size: 18, weight: .bold))
                    .padding(.horizontal, 28)
                    .padding(.vertical, 14)
                    .background(
                        RoundedRectangle(cornerRadius: 14)
                            .fill(
                                showSourceResetAction
                                    ? (errorFocusTarget == .backToEpisodes ? TVTheme.surfaceFocused : TVTheme.surfaceCard)
                                    : (errorFocusTarget == .backToEpisodes ? TVTheme.primaryHover : TVTheme.primary)
                            )
                    )
                    .foregroundColor(TVColors.white)
                    .tvFocusBorder(isFocused: errorFocusTarget == .backToEpisodes, cornerRadius: 14)
                }
                .buttonStyle(TVZeroHighlightButtonStyle())
                .focused($errorFocusTarget, equals: .backToEpisodes)

                Button(action: onRetry) {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.clockwise")
                        Text("重试")
                    }
                    .font(.system(size: 18, weight: .bold))
                    .padding(.horizontal, 28)
                    .padding(.vertical, 14)
                    .background(
                        RoundedRectangle(cornerRadius: 14)
                            .fill(errorFocusTarget == .retry ? TVTheme.surfaceFocused : TVTheme.surfaceCard)
                    )
                    .foregroundColor(TVColors.white)
                    .tvFocusBorder(isFocused: errorFocusTarget == .retry, cornerRadius: 14)
                }
                .buttonStyle(TVZeroHighlightButtonStyle())
                .focused($errorFocusTarget, equals: .retry)

                if canGoNextDrama, let onNextDrama {
                    Button("下一部") { onNextDrama() }
                        .accessibilityIdentifier("player.errorNextDrama")
                }
            }
        }
        .padding(40)
        .background(TVColors.black.opacity(0.92))
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(TVColors.white.opacity(0.15), lineWidth: 1)
        )
        .shadow(color: TVColors.black.opacity(0.8), radius: 30)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                errorFocusTarget = showSourceResetAction ? .openSourceReset : .backToEpisodes
            }
        }
    }
}

#Preview {
    TVPlayerErrorOverlay(
        errorMessage: "网络连接超时",
        isFeedMode: false,
        canGoNextDrama: false,
        onBack: {},
        onRetry: {},
        onNextDrama: nil
    )
    .background(TVColors.black)
}
