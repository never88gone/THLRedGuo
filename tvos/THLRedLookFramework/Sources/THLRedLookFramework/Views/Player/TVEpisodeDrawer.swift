import SwiftUI

// MARK: - 播放器选集大屏右侧抽屉
public struct TVEpisodeDrawer: View {
    @ObservedObject var viewModel: PlayerViewModel
    @Binding var isPresented: Bool

    @FocusState private var focusedEpisode: Int?

    public init(viewModel: PlayerViewModel, isPresented: Binding<Bool>) {
        self.viewModel = viewModel
        self._isPresented = isPresented
    }

    public var body: some View {
        ZStack(alignment: .trailing) {
            // 全屏一体化深色蒙层
            TVColors.black.opacity(0.65)
                .ignoresSafeArea()
                .onTapGesture {
                    isPresented = false
                }

            // 右侧抽屉卡片主体
            VStack(alignment: .leading, spacing: 0) {
                // 顶部标题与提示
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("选集播放")
                            .font(.system(size: 34, weight: .bold))
                            .foregroundColor(TVColors.pureWhite)
                        Text("共 \(viewModel.allEpisodes.count) 集 · 当前第 \(viewModel.currentEpisodeIndex) 集")
                            .font(.system(size: 20))
                            .foregroundColor(TVColors.pureWhite.opacity(0.74))
                    }
                    Spacer()
                    Text("按 Menu 返回")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(TVColors.pureWhite.opacity(0.84))
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .tvLiquidGlassCapsule(.overlay, showShadow: false)
                }
                .padding(.horizontal, 32)
                .padding(.top, 40)
                .padding(.bottom, 20)

                Divider()
                    .background(TVColors.borderSubtle)

                // 集数网格
                ScrollViewReader { scrollProxy in
                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 20), count: 5), spacing: 20) {
                            ForEach(viewModel.allEpisodes) { ep in
                                let isCurrent = (viewModel.currentEpisodeIndex == ep.number)
                                let isEpFocused = (focusedEpisode == ep.number)
                                Button(action: {
                                    let targetNumber = ep.number
                                    NSLog("🎬 [Drawer] 点击 第%d集 按钮", targetNumber)
                                    isPresented = false
                                    Task {
                                        await viewModel.selectEpisode(number: targetNumber)
                                    }
                                }) {
                                    VStack(spacing: 6) {
                                        Text("\(ep.number)")
                                            .font(.system(size: 24, weight: isCurrent ? .black : .bold))
                                            .foregroundColor(TVColors.pureWhite)
                                        if ep.vip {
                                            Text("VIP")
                                                .font(.system(size: 11, weight: .bold))
                                                .foregroundColor(TVColors.vipAccent)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 76)
                                    .background(
                                        Group {
                                            if isEpFocused || isCurrent {
                                                TVLiquidGlassSurface(
                                                    shape: RoundedRectangle(cornerRadius: 14, style: .continuous),
                                                    variant: isCurrent ? .prominent : .focused,
                                                    isFocused: isEpFocused,
                                                    isSelected: isCurrent
                                                )
                                            } else {
                                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                    .fill(TVColors.white.opacity(0.08))
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                            .stroke(TVColors.white.opacity(0.08), lineWidth: 0.75)
                                                    )
                                            }
                                        }
                                    )
                                    .shadow(
                                        color: isEpFocused ? TVColors.glassGlowFocused : .clear,
                                        radius: isEpFocused ? 12 : 0,
                                        x: 0,
                                        y: isEpFocused ? 4 : 0
                                    )
                                    .scaleEffect(isEpFocused ? TVTheme.defaultScale : 1.0)
                                    .animation(TVTheme.focusSpringAnimation, value: isEpFocused)
                                }
                                .buttonStyle(TVZeroHighlightButtonStyle())
                                .focusEffectDisabled()
                                .focused($focusedEpisode, equals: ep.number)
                                .accessibilityIdentifier("drawer.episode.\(ep.number)")
                                .id(ep.number)
                                .padding(4)
                            }
                        }
                        .padding(.top, 24)
                        .padding(.bottom, 48)
                        .padding(.horizontal, 28)
                    }
                    .onAppear {
                        scrollProxy.scrollTo(viewModel.currentEpisodeIndex, anchor: .center)
                    }
                }
            }
            .frame(width: 760)
            .frame(maxHeight: .infinity)
            .tvLiquidGlass(.overlay, cornerRadius: 28)
            .padding(.vertical, 24)
            .padding(.trailing, 24)
            .defaultFocus($focusedEpisode, viewModel.currentEpisodeIndex)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .onExitCommand {
            isPresented = false
        }
        .onAppear {
            let targetEp = viewModel.currentEpisodeIndex
            NSLog("🎬 [Drawer] TVEpisodeDrawer onAppear, targetEp=%d", targetEp)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                focusedEpisode = targetEp
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                if focusedEpisode == nil {
                    focusedEpisode = targetEp
                }
            }
        }
    }
}

#Preview("TVEpisodeDrawer") {
    TVEpisodeDrawer(
        viewModel: PlayerViewModel(drama: Drama(id: "1", title: "测试"), allEpisodes: [Episode(id: "1", title: "第 1 集", number: 1)]),
        isPresented: .constant(true)
    )
}
