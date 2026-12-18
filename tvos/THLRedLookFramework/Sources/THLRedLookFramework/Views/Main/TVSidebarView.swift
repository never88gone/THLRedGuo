import SwiftUI

/// 侧边栏导航主视图（参考 thldytv 的 SidebarView 与 SidebarTabButton）
/// 取代旧式顶部导航栏，提供垂直排布的高性能焦点导航与沉浸式抽屉控制
public struct TVSidebarView: View {
    @Binding public var selectedTab: TVAppTab
    public var focusedNavTab: FocusState<TVAppTab?>.Binding
    public let onSelectTab: (TVAppTab) -> Void
    public let onMoveRight: (TVAppTab) -> Void
    public var onRefreshCurrentTab: (() -> Void)? = nil

    public init(
        selectedTab: Binding<TVAppTab>,
        focusedNavTab: FocusState<TVAppTab?>.Binding,
        onSelectTab: @escaping (TVAppTab) -> Void,
        onMoveRight: @escaping (TVAppTab) -> Void,
        onRefreshCurrentTab: (() -> Void)? = nil
    ) {
        self._selectedTab = selectedTab
        self.focusedNavTab = focusedNavTab
        self.onSelectTab = onSelectTab
        self.onMoveRight = onMoveRight
        self.onRefreshCurrentTab = onRefreshCurrentTab
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 顶部 Logo 与应用名称区（品牌标识统一为糖葫芦Haw）
            HStack(spacing: 12) {
                THLRedLookResourceBundle.swiftUIImage(named: "applogo")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 11))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11)
                            .stroke(TVColors.borderMedium, lineWidth: 1.2)
                    )
                    .shadow(color: TVTheme.primary.opacity(0.4), radius: 8, x: 0, y: 3)

                Text(THLRedLookSDK.configuration.appDisplayName)
                    .font(.system(size: 24, weight: .black, design: .rounded))
                    .foregroundColor(TVColors.textPrimary)
                    .tracking(0.5)
            }
            .padding(.horizontal, 16)
            .padding(.top, 36)
            .padding(.bottom, 24)

            // Tab 导航列表（垂直排列，高度调至适中轻盈的 58pt，比例协调优雅）
            VStack(alignment: .leading, spacing: 12) {
                ForEach(TVAppTab.allCases) { tab in
                    let isFocused = (focusedNavTab.wrappedValue == tab)
                    TVSidebarTabButton(
                        tab: tab,
                        isSelected: selectedTab == tab,
                        isFocused: isFocused,
                        action: {
                            selectedTab = tab
                            onSelectTab(tab)
                        },
                        onMoveRight: {
                            selectedTab = tab
                            onMoveRight(tab)
                        }
                    )
                    .focused(focusedNavTab, equals: tab)
                    .accessibilityIdentifier("nav.\(tab.rawValue)")
                }
            }
            .padding(.horizontal, 14)
            .focusSection()
            .defaultFocus(focusedNavTab, selectedTab)

            Spacer()

            // 底部版本与平台标识
            VStack(alignment: .leading, spacing: 3) {
                Text("糖葫芦Haw v\(appVersion)")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundColor(TVColors.textSecondary)
                Text("Apple TV • 原生播放")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundColor(TVColors.textMuted)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onPlayPauseCommand {
            onRefreshCurrentTab?()
        }
    }
}

#Preview {
    struct PreviewWrapper: View {
        @State var selectedTab: TVAppTab = .catalog
        @FocusState var focusedTab: TVAppTab?
        var body: some View {
            TVSidebarView(
                selectedTab: $selectedTab,
                focusedNavTab: $focusedTab,
                onSelectTab: { _ in },
                onMoveRight: { _ in }
            )
            .frame(width: 320)
            .background(TVColors.background)
        }
    }
    return PreviewWrapper()
}
