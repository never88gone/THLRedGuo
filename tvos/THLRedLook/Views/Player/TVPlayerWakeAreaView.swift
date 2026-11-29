import SwiftUI

struct TVPlayerWakeAreaView: View {
    let playbackAccessibilityValue: String
    let onQuickSeek: (Double) -> Void
    let onPanBegan: () -> Void
    let onPanChanged: (CGFloat) -> Void
    let onPanEnded: () -> Void
    let onUpCommand: () -> Void
    let onDownCommand: () -> Void
    let onSelect: () -> Void
    let onTouchTap: () -> Void
    let onMenu: () -> Void
    let onMoveCommand: (MoveCommandDirection) -> Void

    @FocusState private var activeWakeFocus: PlayerWakeFocusArea?

    var body: some View {
        TVRemoteTouchSurfaceView(
            accessibilityValue: playbackAccessibilityValue,
            onPanBegan: onPanBegan,
            onPanChanged: onPanChanged,
            onPanEnded: onPanEnded,
            onLeftArrow: { onQuickSeek(-10) },
            onRightArrow: { onQuickSeek(10) },
            onUpArrow: onUpCommand,
            onDownArrow: onDownCommand,
            onSelect: onSelect,
            onTouchTap: onTouchTap,
            onPlayPause: nil,
            onMenu: onMenu
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .focused($activeWakeFocus, equals: .centerWake)
        .onExitCommand(perform: onMenu)
        .onMoveCommand(perform: onMoveCommand)
        .defaultFocus($activeWakeFocus, .centerWake)
    }
}

#Preview {
    TVPlayerWakeAreaView(
        playbackAccessibilityValue: "00:00 / 02:00",
        onQuickSeek: { _ in },
        onPanBegan: {},
        onPanChanged: { _ in },
        onPanEnded: {},
        onUpCommand: {},
        onDownCommand: {},
        onSelect: {},
        onTouchTap: {},
        onMenu: {},
        onMoveCommand: { _ in }
    )
}
