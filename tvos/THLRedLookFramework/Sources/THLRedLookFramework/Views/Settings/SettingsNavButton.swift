import SwiftUI

// MARK: - 左侧导航按钮（无白底纯净焦点，带双态清晰指示）
public struct SettingsNavButton: View {
    public let category: SettingsCategory
    public let isSelected: Bool
    public let isFocused: Bool
    public let action: () -> Void

    public init(
        category: SettingsCategory,
        isSelected: Bool,
        isFocused: Bool,
        action: @escaping () -> Void
    ) {
        self.category = category
        self.isSelected = isSelected
        self.isFocused = isFocused
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                // 左侧选中条指示器（获焦时为纯白发光条，选中未获焦时为品牌红指示条，未选中时隐藏）
                RoundedRectangle(cornerRadius: 2.5)
                    .fill(isFocused ? TVColors.pureWhite : (isSelected ? TVTheme.primary : TVColors.clear))
                    .frame(width: isFocused ? 5 : 4, height: isFocused ? 28 : 22)

                Image(systemName: category.icon)
                    .font(.system(size: isFocused ? 26 : 24, weight: (isFocused || isSelected) ? .bold : .semibold))
                    .foregroundColor(isFocused ? TVColors.pureWhite : (isSelected ? TVTheme.primary : TVColors.textSecondary))
                    .frame(width: 32)

                VStack(alignment: .leading, spacing: 3) {
                    Text(category.title)
                        .font(.system(size: 22, weight: isFocused ? .heavy : (isSelected ? .bold : .medium)))
                        .foregroundColor(isFocused ? TVColors.pureWhite : (isSelected ? TVColors.textPrimary : TVColors.textSecondary))
                        .lineLimit(1)
                    Text(category.subtitle)
                        .font(.system(size: 14))
                        .foregroundColor(isFocused ? TVColors.pureWhite.opacity(0.92) : (isSelected ? TVColors.textSecondary : TVColors.textMuted))
                        .lineLimit(1)
                }

                Spacer()

                if isFocused {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 16, weight: .black))
                        .foregroundColor(TVColors.pureWhite)
                } else if isSelected {
                    Circle()
                        .fill(TVTheme.primary)
                        .frame(width: 8, height: 8)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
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
                            .fill(TVColors.primary.opacity(0.10))
                    } else {
                        Color.clear
                    }
                }
            )
            .shadow(
                color: isFocused ? TVColors.glassGlowFocused : .clear,
                radius: isFocused ? 12 : 0,
                x: 0,
                y: isFocused ? 4 : 0
            )
            .scaleEffect(isFocused ? 1.03 : 1.0)
            .animation(TVTheme.focusSpringAnimation, value: isFocused)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .buttonStyle(TVZeroHighlightButtonStyle())
        .focusEffectDisabled()
        .accessibilityIdentifier("settings.nav.\(category.rawValue)")
    }
}

#Preview {
    SettingsNavButton(category: .about, isSelected: true, isFocused: true, action: {})
        .padding()
        .background(TVColors.black)
}
