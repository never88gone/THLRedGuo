import SwiftUI

struct TVButtonLabel: View {
    let title: String
    let icon: String?
    let isProminent: Bool
    let isFocused: Bool
    @Environment(\.isFocused) private var envIsFocused

    var body: some View {
        let effectiveFocused = isFocused || envIsFocused
        HStack(spacing: 12) {
            if let ic = icon {
                Image(systemName: ic)
                    .font(.system(size: 26, weight: .bold))
                    .foregroundColor(isProminent ? TVColors.pureWhite : (effectiveFocused ? TVColors.textPrimary : TVColors.primary))
            }
            if !title.isEmpty {
                Text(title)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(isProminent ? TVColors.pureWhite : TVColors.textPrimary)
            }
        }
        .padding(.horizontal, title.isEmpty ? 26 : 34)
        .padding(.vertical, 18)
        .frame(minHeight: 66)
        .background(
            Group {
                if effectiveFocused || isProminent {
                    TVLiquidGlassSurface(
                        shape: RoundedRectangle(cornerRadius: 16, style: .continuous),
                        variant: isProminent ? .prominent : .focused,
                        isFocused: effectiveFocused,
                        isSelected: isProminent
                    )
                } else {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(TVColors.buttonNeutral)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(TVColors.borderSubtle, lineWidth: 1)
                        )
                }
            }
        )
        .shadow(
            color: effectiveFocused ? (isProminent ? TVColors.glassGlowFocused : TVTheme.focusedShadowColor) : (isProminent ? TVColors.glassGlowAccent : .clear),
            radius: effectiveFocused ? 16 : (isProminent ? 10 : 0),
            x: 0,
            y: effectiveFocused ? 5 : 2
        )
        .scaleEffect(effectiveFocused ? 1.06 : 1.0)
        .animation(TVTheme.focusSpringAnimation, value: effectiveFocused)
    }
}

#Preview {
    TVButtonLabel(title: "播放正片", icon: "play.fill", isProminent: true, isFocused: true)
        .padding()
        .background(TVColors.black)
}
