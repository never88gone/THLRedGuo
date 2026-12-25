import SwiftUI

struct TvButtonHelper: View {
    let configuration: ButtonStyle.Configuration
    let variant: TvButtonVariant
    let cornerRadius: CGFloat
    let isFocusedExternal: Bool

    @Environment(\.isFocused) var envIsFocused

    var isFocused: Bool {
        isFocusedExternal || envIsFocused
    }

    var body: some View {
        configuration.label
            .foregroundColor(foregroundColors)
            .tvLiquidGlass(
                liquidGlassVariant,
                cornerRadius: cornerRadius,
                isFocused: isFocused,
                isSelected: variant == .primary
            )
            .scaleEffect(isFocused ? TVTheme.defaultScale : 1.0)
            .animation(TVTheme.focusSpringAnimation, value: isFocused)
    }

    private var liquidGlassVariant: TVLiquidGlassVariant {
        switch variant {
        case .primary, .destructive:
            return .prominent
        case .plain, .secondary:
            return .surface
        }
    }

    private var foregroundColors: Color {
        switch variant {
        case .primary, .destructive:
            return TVColors.pureWhite
        case .plain, .secondary:
            return TVColors.textPrimary
        }
    }
}

#Preview {
    Button("测试按钮") {}
        .buttonStyle(TvButtonStyle(variant: .primary))
        .padding(40)
        .background(TVColors.background)
}
