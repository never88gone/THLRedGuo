import SwiftUI

struct TVCapsuleButtonLabel: View {
    let title: String
    let isSelected: Bool
    let externalFocused: Bool
    let isCompact: Bool
    let isLarge: Bool
    let onFocused: (() -> Void)?

    init(
        title: String,
        isSelected: Bool,
        externalFocused: Bool,
        isCompact: Bool,
        isLarge: Bool = false,
        onFocused: (() -> Void)?
    ) {
        self.title = title
        self.isSelected = isSelected
        self.externalFocused = externalFocused
        self.isCompact = isCompact
        self.isLarge = isLarge
        self.onFocused = onFocused
    }

    @Environment(\.isFocused) private var envIsFocused

    var isFocused: Bool {
        externalFocused || envIsFocused
    }

    private var fontSize: CGFloat {
        if isLarge {
            return isFocused ? 28 : 26
        }
        return isCompact ? (isFocused ? 22 : 20) : (isFocused ? 26 : 24)
    }

    private var horizontalPadding: CGFloat {
        if isLarge {
            return isFocused ? 28 : 24
        }
        return isCompact ? (isFocused ? 24 : 20) : (isFocused ? 32 : 28)
    }

    private var verticalPadding: CGFloat {
        if isLarge {
            return isFocused ? 18 : 16
        }
        return isCompact ? (isFocused ? 13 : 11) : (isFocused ? 16 : 14)
    }

    var body: some View {
        Text(title)
            .font(.system(
                size: fontSize,
                weight: (isFocused || isSelected) ? .heavy : .medium
            ))
            .foregroundColor(textColor)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .background(
                Group {
                    if isFocused || isSelected {
                        TVLiquidGlassSurface(
                            shape: Capsule(),
                            variant: isSelected ? .prominent : .focused,
                            isFocused: isFocused,
                            isSelected: isSelected
                        )
                    } else {
                        Capsule()
                            .fill(TVColors.subtleSurfaceHigh)
                            .overlay(
                                Capsule()
                                    .stroke(TVColors.borderSubtle, lineWidth: 0.85)
                            )
                    }
                }
            )
            .shadow(
                color: isFocused ? (isSelected ? TVColors.glassGlowFocused : TVTheme.focusedShadowColor) : (isSelected ? TVColors.glassGlowAccent : .clear),
                radius: isFocused ? (isCompact ? 10 : 14) : (isSelected ? 8 : 0),
                x: 0,
                y: isFocused ? 4 : 2
            )
            .scaleEffect(isFocused ? (isCompact ? 1.05 : 1.07) : 1.0)
            .animation(TVTheme.focusSpringAnimation, value: isFocused)
            .onChange(of: isFocused) { focused in
                if focused {
                    onFocused?()
                }
            }
    }

    private var textColor: Color {
        if isFocused {
            return isSelected ? TVColors.pureWhite : TVColors.textPrimary
        }
        if isSelected {
            return TVColors.pureWhite
        }
        return TVColors.textSecondary
    }
}

#Preview {
    TVCapsuleButtonLabel(
        title: "第 1-30 集",
        isSelected: true,
        externalFocused: false,
        isCompact: false,
        isLarge: false,
        onFocused: nil
    )
    .padding()
    .background(TVColors.black)
}
