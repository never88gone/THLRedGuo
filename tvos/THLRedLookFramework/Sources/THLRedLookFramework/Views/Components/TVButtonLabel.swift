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
        .tvLiquidGlass(
            isProminent ? .prominent : .surface,
            cornerRadius: 16,
            isFocused: effectiveFocused,
            isSelected: isProminent
        )
        .scaleEffect(effectiveFocused ? 1.08 : 1.0)
        .animation(TVTheme.focusSpringAnimation, value: effectiveFocused)
    }
}

#Preview {
    TVButtonLabel(title: "播放正片", icon: "play.fill", isProminent: true, isFocused: true)
        .padding()
        .background(TVColors.black)
}
