import SwiftUI

// MARK: - 联系方式面板主视图
public struct SettingsContactPanel: View {
    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            VStack(alignment: .leading, spacing: 6) {
                Text("联系方式")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundColor(TVColors.textPrimary)
                Text("如有任何功能建议、体验反馈或技术问题，欢迎加入官方群组或通过邮件联系我们。")
                    .font(.subheadline)
                    .foregroundColor(TVColors.textSecondary)
            }

            // 1. Telegram 官方交流与反馈卡片（大屏扫码）
            ContactTelegramCard()

            // 2. 电子邮箱与反馈渠道卡片
            ContactEmailCard()

            if let exitHandler = THLRedLookSDK.configuration.onExitToHostApp {
                HostAppSwitchCard(
                    title: THLRedLookSDK.configuration.exitActionTitle ?? "返回主模式",
                    subtitle: THLRedLookSDK.configuration.exitActionSubtitle ?? "退出当前界面并切回主功能页面",
                    onTrigger: exitHandler
                )
            }
        }
    }
}

private struct HostAppSwitchCard: View {
    let title: String
    let subtitle: String
    let onTrigger: @MainActor () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        Button {
            onTrigger()
        } label: {
            HStack(spacing: 24) {
                Image(systemName: "arrow.uturn.backward.circle.fill")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundColor(TVTheme.primary)

                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(.system(size: 24, weight: .bold))
                        .foregroundColor(TVColors.textPrimary)
                    Text(subtitle)
                        .font(.system(size: 16))
                        .foregroundColor(TVColors.textSecondary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(TVColors.textSecondary)
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 22)
                    .fill(isFocused ? TVColors.contactFocusedBg : TVColors.contactDefaultBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22)
                    .stroke(isFocused ? TVTheme.primary : TVColors.borderSubtle, lineWidth: isFocused ? 2 : 1)
            )
            .tvFocusBorder(isFocused: isFocused, cornerRadius: 22)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .buttonStyle(TVZeroHighlightButtonStyle())
        .focused($isFocused)
        .focusEffectDisabled()
        .accessibilityIdentifier("settings.contact.switchToHost")
    }
}

#Preview {
    SettingsContactPanel()
        .padding(50)
        .background(TVColors.background)
}
