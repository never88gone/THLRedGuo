import SwiftUI

// MARK: - 统一标准矩形焦点按钮
public struct TVButton: View {
    public let title: String
    public var icon: String? = nil
    public var isProminent: Bool = false
    public var isFocused: Bool = false
    public var accessibilityID: String? = nil
    public var onUpCommand: (() -> Void)? = nil
    public var onDownCommand: (() -> Void)? = nil
    public var onLeftCommand: (() -> Void)? = nil
    public var onRightCommand: (() -> Void)? = nil
    public let action: () -> Void

    @FocusState private var internalIsFocused: Bool
    @Environment(\.isFocused) private var envIsFocused

    public init(
        title: String,
        icon: String? = nil,
        isProminent: Bool = false,
        isFocused: Bool = false,
        isExternalFocused: Bool? = nil,
        accessibilityID: String? = nil,
        onUpCommand: (() -> Void)? = nil,
        onDownCommand: (() -> Void)? = nil,
        onLeftCommand: (() -> Void)? = nil,
        onRightCommand: (() -> Void)? = nil,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.icon = icon
        self.isProminent = isProminent
        self.isFocused = isExternalFocused ?? isFocused
        self.accessibilityID = accessibilityID
        self.onUpCommand = onUpCommand
        self.onDownCommand = onDownCommand
        self.onLeftCommand = onLeftCommand
        self.onRightCommand = onRightCommand
        self.action = action
    }

    public func accessibilityIdentifier(_ id: String) -> TVButton {
        var copy = self
        copy.accessibilityID = id
        return copy
    }

    public var body: some View {
        let activeFocused = isFocused || envIsFocused || internalIsFocused
        Button(action: action) {
            TVButtonLabel(
                title: title,
                icon: icon,
                isProminent: isProminent,
                isFocused: activeFocused
            )
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
        .buttonStyle(TVZeroHighlightButtonStyle())
        .focused($internalIsFocused)
        .focusEffectDisabled()
        .accessibilityIdentifier(accessibilityID ?? title)
        .onMoveCommand { direction in
            switch direction {
            case .up:
                onUpCommand?()
            case .down:
                onDownCommand?()
            case .left:
                onLeftCommand?()
            case .right:
                onRightCommand?()
            @unknown default:
                break
            }
        }
    }
}

#Preview("TVButton Showcase") {
    VStack(spacing: 20) {
        TVButton(title: "立即播放", icon: "play.fill", isProminent: true, isFocused: true) {}
        TVButton(title: "加入追剧", icon: "heart", isProminent: false, isFocused: false) {}
    }
    .padding(60)
    .background(TVColors.background)
}
