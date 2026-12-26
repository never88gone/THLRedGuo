import SwiftUI

public struct TVNavigationAvatarIcon: View {
    public let avatarURL: URL?
    public let displayName: String
    public let size: CGFloat
    public let isFocused: Bool
    public let isSelected: Bool

    public init(
        avatarURL: URL?,
        displayName: String,
        size: CGFloat,
        isFocused: Bool = false,
        isSelected: Bool = false
    ) {
        self.avatarURL = avatarURL
        self.displayName = displayName
        self.size = size
        self.isFocused = isFocused
        self.isSelected = isSelected
    }

    private var remoteImagesDisabled: Bool {
        ProcessInfo.processInfo.environment["DISABLE_REMOTE_IMAGES"] == "1"
    }

    private var initialLetter: String {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "" }
        return String(first).uppercased()
    }

    public var body: some View {
        Group {
            if !remoteImagesDisabled, let avatarURL {
                AsyncImage(url: avatarURL) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        fallbackBadge
                    }
                }
            } else {
                fallbackBadge
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(
            Circle()
                .stroke(
                    isFocused
                        ? TVColors.pureWhite.opacity(0.92)
                        : (isSelected ? TVColors.primary.opacity(0.75) : TVColors.borderSelected),
                    lineWidth: isFocused ? 2.0 : 1.4
                )
        )
    }

    @ViewBuilder
    private var fallbackBadge: some View {
        ZStack {
            Circle()
                .fill(
                    isFocused
                        ? TVColors.pureWhite.opacity(0.24)
                        : TVColors.primary.opacity(0.18)
                )

            if !initialLetter.isEmpty && displayName != "我的" {
                Text(initialLetter)
                    .font(.system(size: size * 0.46, weight: .bold, design: .rounded))
                    .foregroundColor(isFocused ? TVColors.pureWhite : TVColors.primary)
            } else {
                Image(systemName: "person.fill")
                    .font(.system(size: size * 0.48, weight: .bold))
                    .foregroundColor(isFocused ? TVColors.pureWhite : TVColors.primary)
            }
        }
    }
}

/// 侧边栏单个 Tab 按钮（参考 thldytv 的 SidebarTabButton 规范）
public struct TVSidebarTabButton: View {
    public let tab: TVAppTab
    public let presentation: TVTabPresentation?
    public let isSelected: Bool
    public let isFocused: Bool
    public let action: () -> Void
    public let onMoveRight: () -> Void

    public init(
        tab: TVAppTab,
        presentation: TVTabPresentation? = nil,
        isSelected: Bool,
        isFocused: Bool,
        action: @escaping () -> Void,
        onMoveRight: @escaping () -> Void
    ) {
        self.tab = tab
        self.presentation = presentation
        self.isSelected = isSelected
        self.isFocused = isFocused
        self.action = action
        self.onMoveRight = onMoveRight
    }

    private var resolvedPresentation: TVTabPresentation {
        presentation ?? tab.presentation(loggedIn: false, nickname: nil, avatar: nil)
    }

    private var contentColor: Color {
        if isFocused {
            return TVColors.pureWhite
        }
        if isSelected {
            return TVColors.textPrimary
        }
        return TVColors.textSecondary
    }

    private var iconColor: Color {
        if isFocused {
            return TVColors.pureWhite
        }
        if isSelected {
            return TVTheme.primary
        }
        return TVColors.textSecondary
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                if resolvedPresentation.isAccountAvatar {
                    TVNavigationAvatarIcon(
                        avatarURL: resolvedPresentation.avatarURL,
                        displayName: resolvedPresentation.title,
                        size: 34,
                        isFocused: isFocused,
                        isSelected: isSelected
                    )
                    .frame(width: 36)
                } else {
                    Image(systemName: resolvedPresentation.systemIcon)
                        .font(.system(size: 28, weight: .bold))
                        .foregroundColor(iconColor)
                        .frame(width: 36)
                }

                Text(resolvedPresentation.title)
                    .font(.system(size: 24, weight: isFocused || isSelected ? .heavy : .bold))
                    .foregroundColor(contentColor)
                    .lineLimit(1)
                    .minimumScaleFactor(resolvedPresentation.isAccountAvatar ? 0.65 : 1.0)
                    .allowsTightening(true)
                    .truncationMode(.tail)
            }
            .padding(.vertical, 16)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
            .background(
                Group {
                    if isFocused {
                        TVLiquidGlassSurface(
                            shape: RoundedRectangle(cornerRadius: 16, style: .continuous),
                            variant: .prominent,
                            isFocused: true,
                            isSelected: true
                        )
                    } else if isSelected {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(TVColors.primary.opacity(0.12))
                    } else {
                        Color.clear
                    }
                }
            )
            .shadow(
                color: isFocused ? TVColors.glassGlowFocused : .clear,
                radius: isFocused ? 14 : 0,
                x: 0,
                y: isFocused ? 4 : 0
            )
            .scaleEffect(isFocused ? 1.04 : 1.0)
            .animation(TVTheme.focusSpringAnimation, value: isFocused)
        }
        .buttonStyle(TVZeroHighlightButtonStyle())
        .focusEffectDisabled()
        .onMoveCommand { direction in
            if direction == .right {
                onMoveRight()
            }
        }
    }
}

#Preview {
    TVSidebarTabButton(tab: .catalog, isSelected: true, isFocused: true, action: {}, onMoveRight: {})
        .padding()
        .background(TVColors.background)
}
