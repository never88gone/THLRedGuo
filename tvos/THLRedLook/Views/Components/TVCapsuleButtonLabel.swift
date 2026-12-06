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
            .background(backgroundView)
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(borderStrokeColor, lineWidth: borderWidth)
            )
            .scaleEffect(isFocused ? (isCompact ? 1.05 : 1.08) : 1.0)
            .shadow(color: shadowColor, radius: isCompact ? (isFocused ? 10 : 0) : shadowRadius, y: isFocused ? (isCompact ? 2 : 4) : 0)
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

    private var borderStrokeColor: Color {
        if isFocused {
            return isSelected ? TVColors.pureWhite : TVColors.focusedBorderColor
        }
        if isSelected {
            return TVColors.borderSelected
        }
        return TVColors.borderMedium
    }

    private var borderWidth: CGFloat {
        if isFocused {
            return TVTheme.focusedCapsuleBorderWidth
        }
        if isSelected {
            return 2.0
        }
        return 1.0
    }

    private var shadowColor: Color {
        if isFocused {
            return isSelected ? TVColors.focusedShadowStrong : TVColors.focusedShadowColor
        }
        if isSelected {
            return TVColors.red.opacity(0.4)
        }
        return TVColors.clear
    }

    private var shadowRadius: CGFloat {
        if isFocused {
            return isLarge ? 20.0 : 16.0
        }
        if isSelected {
            return isLarge ? 10.0 : 8.0
        }
        return 0
    }

    @ViewBuilder
    private var backgroundView: some View {
        if isFocused {
            if isSelected {
                TVColors.capsuleSelectedGradient
            } else {
                TVColors.surfaceFocused
            }
        } else {
            if isSelected {
                TVColors.capsuleDefaultGradient
            } else {
                TVColors.surfaceCard
            }
        }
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
