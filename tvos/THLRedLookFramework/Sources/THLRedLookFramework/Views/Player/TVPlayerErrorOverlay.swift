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
                        .tvLiquidGlass(.prominent, cornerRadius: 14, isFocused: errorFocusTarget == .openSourceReset, isSelected: true)
                        .foregroundColor(TVColors.white)
                        .scaleEffect(errorFocusTarget == .openSourceReset ? TVTheme.defaultScale : 1.0)
                        .animation(TVTheme.focusSpringAnimation, value: errorFocusTarget == .openSourceReset)
                        .focusEffectDisabled()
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
                    .tvLiquidGlass(
                        showSourceResetAction ? .overlay : .prominent,
                        cornerRadius: 14,
                        isFocused: errorFocusTarget == .backToEpisodes,
                        isSelected: !showSourceResetAction
                    )
                    .foregroundColor(TVColors.white)
                    .scaleEffect(errorFocusTarget == .backToEpisodes ? TVTheme.defaultScale : 1.0)
                    .animation(TVTheme.focusSpringAnimation, value: errorFocusTarget == .backToEpisodes)
                    .focusEffectDisabled()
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
                    .tvLiquidGlass(.overlay, cornerRadius: 14, isFocused: errorFocusTarget == .retry)
                    .foregroundColor(TVColors.white)
                    .scaleEffect(errorFocusTarget == .retry ? TVTheme.defaultScale : 1.0)
                    .animation(TVTheme.focusSpringAnimation, value: errorFocusTarget == .retry)
                    .focusEffectDisabled()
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
        .tvLiquidGlass(.overlay, cornerRadius: 24)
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
