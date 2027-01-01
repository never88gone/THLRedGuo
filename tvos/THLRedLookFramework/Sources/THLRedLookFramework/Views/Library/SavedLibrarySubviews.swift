import SwiftUI

struct LibraryEmptyStateView: View {
    let message: String
    let buttonTitle: String
    let buttonIcon: String
    let isFocused: Bool
    let focusedTarget: FocusState<LibraryFocusTarget?>.Binding
    let onUpCommand: () -> Void
    let onLeftCommand: () -> Void
    let action: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Text(message)
                .font(.system(size: 29, weight: .medium))
            TVButton(
                title: buttonTitle,
                icon: buttonIcon,
                isFocused: isFocused,
                onUpCommand: onUpCommand,
                onLeftCommand: onLeftCommand,
                action: action
            )
            .focused(focusedTarget, equals: .emptyAction)
            .accessibilityIdentifier("library.emptyAction")
            .id(LibraryFocusTarget.emptyAction)
        }
        .frame(maxWidth: .infinity, minHeight: 300)
    }
}

struct LibraryAccountBadgeLabel: View {
    let officialAccount: Bool
    let nickname: String?
    let avatarURL: String?
    let isFocused: Bool

    var body: some View {
        HStack(spacing: 12) {
            if officialAccount {
                TVAvatarCachedImage(urlString: avatarURL, size: 36) {
                    Image(systemName: "person.crop.circle.fill").resizable()
                }
                .overlay(Circle().stroke(TVColors.borderMedium, lineWidth: 1.2))
                Text(nickname ?? "红果用户")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(isFocused ? TVColors.pureWhite : TVColors.textPrimary)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(isFocused ? TVColors.pureWhite.opacity(0.85) : TVColors.textMuted)
            } else {
                Image(systemName: "person.crop.circle.badge.plus")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(isFocused ? TVColors.pureWhite : TVColors.primary)
                Text("登录")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(isFocused ? TVColors.pureWhite : TVColors.textPrimary)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .tvLiquidGlass(.surface, cornerRadius: 18, isFocused: isFocused)
        .scaleEffect(isFocused ? 1.05 : 1.0)
        .animation(TVTheme.focusSpringAnimation, value: isFocused)
        .focusEffectDisabled()
    }
}
