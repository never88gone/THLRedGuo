import SwiftUI

/// 侧边栏单个 Tab 按钮（参考 thldytv 的 SidebarTabButton 规范）
public struct TVSidebarTabButton: View {
    public let tab: TVAppTab
    public let isSelected: Bool
    public let isFocused: Bool
    public let action: () -> Void
    public let onMoveRight: () -> Void

    public init(
        tab: TVAppTab,
        isSelected: Bool,
        isFocused: Bool,
        action: @escaping () -> Void,
        onMoveRight: @escaping () -> Void
    ) {
        self.tab = tab
        self.isSelected = isSelected
        self.isFocused = isFocused
        self.action = action
        self.onMoveRight = onMoveRight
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
            HStack(spacing: 16) {
                Image(systemName: tab.icon)
                    .font(.system(size: 28, weight: .bold))
                    .foregroundColor(iconColor)
                    .frame(width: 36)

                Text(tab.title)
                    .font(.system(size: 24, weight: isFocused || isSelected ? .heavy : .bold))
                    .foregroundColor(contentColor)
                    .lineLimit(1)

                Spacer()
            }
            .padding(.vertical, 16)
            .padding(.horizontal, 18)
            .frame(minHeight: 68)
            .tvLiquidGlass(
                isFocused ? .prominent : (isSelected ? .accent : .surface),
                cornerRadius: 18,
                isFocused: isFocused,
                isSelected: isSelected
            )
            .scaleEffect(isFocused ? 1.05 : 1.0)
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
