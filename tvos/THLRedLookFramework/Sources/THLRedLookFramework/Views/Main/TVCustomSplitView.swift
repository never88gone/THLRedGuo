import SwiftUI

/// 针对 tvOS 系统 NavigationSplitView 提供的自定义替代方案（参考 thldytv 规范）
/// 采用全屏内容底层 + 左侧悬浮高奢毛玻璃抽屉侧边栏，规避系统自带原生导航栏的焦点 Bug 与高度挤占
public struct TVCustomSplitView<Sidebar: View, Detail: View>: View {
    @Binding var columnVisibility: NavigationSplitViewVisibility
    @ViewBuilder let sidebar: () -> Sidebar
    @ViewBuilder let detail: () -> Detail

    public init(
        columnVisibility: Binding<NavigationSplitViewVisibility>,
        @ViewBuilder sidebar: @escaping () -> Sidebar,
        @ViewBuilder detail: @escaping () -> Detail
    ) {
        self._columnVisibility = columnVisibility
        self.sidebar = sidebar
        self.detail = detail
    }

    public var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                detail()
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                    .clipped()
                    .disabled(columnVisibility != .detailOnly)
                    .focusSection()
                    .zIndex(0)

                if columnVisibility != .detailOnly {
                    ZStack(alignment: .topLeading) {
                        LinearGradient(
                            colors: [
                                TVColors.sidebarScrimLeading,
                                TVColors.sidebarScrimMid,
                                TVColors.sidebarScrimTrailing
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .transition(.opacity)

                        HStack(alignment: .top, spacing: 0) {
                            sidebar()
                                .frame(width: 280)
                                .tvLiquidGlass(.elevated, cornerRadius: 28)
                                .padding(.leading, 36)
                                .padding(.top, 32)
                                .padding(.bottom, 32)
                                .transition(.move(edge: .leading).combined(with: .opacity))
                                .focusSection()

                            Spacer(minLength: 0)
                        }
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                    .zIndex(10)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .animation(.spring(response: 0.35, dampingFraction: 0.82), value: columnVisibility)
        }
        .ignoresSafeArea()
    }
}

#Preview {
    TVCustomSplitView(
        columnVisibility: .constant(.all),
        sidebar: {
            Text("侧边栏")
                .foregroundColor(TVColors.textPrimary)
                .padding()
        },
        detail: {
            Text("主内容区域")
                .foregroundColor(TVColors.textPrimary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(TVColors.backgroundGradient)
        }
    )
}
