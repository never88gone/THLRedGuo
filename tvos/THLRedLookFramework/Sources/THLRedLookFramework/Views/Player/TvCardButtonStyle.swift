import SwiftUI

// MARK: - tvOS 专属卡片焦点按钮样式
public struct TvCardButtonStyle: ButtonStyle {
    public let isSelected: Bool
    public let isFocused: Bool

    public init(isSelected: Bool = false, isFocused: Bool = false) {
        self.isSelected = isSelected
        self.isFocused = isFocused
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .tvLiquidGlass(
                isSelected ? .accent : .overlay,
                cornerRadius: 14,
                isFocused: isFocused,
                isSelected: isSelected
            )
            .scaleEffect(isFocused ? 1.025 : 1.0)
            .animation(.easeInOut(duration: 0.16), value: isFocused)
    }
}
