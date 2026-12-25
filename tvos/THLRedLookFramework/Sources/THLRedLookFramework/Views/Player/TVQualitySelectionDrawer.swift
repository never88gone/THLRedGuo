import SwiftUI

public struct TVQualitySelectionDrawer: View {
    @ObservedObject var viewModel: PlayerViewModel
    @Binding var isPresented: Bool
    @FocusState private var focusedQuality: Int?

    public var body: some View {
        ZStack(alignment: .trailing) {
            TVColors.black.opacity(0.65)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    viewModel.restoreFocusTarget = .quality
                    isPresented = false
                }
            VStack(alignment: .leading, spacing: 24) {
                Text("播放清晰度").font(.system(size: 42, weight: .bold)).foregroundStyle(TVColors.pureWhite)
                Text("当前播放：" + PlaybackPlan.qualityLabel(viewModel.selectedQuality))
                    .font(.system(size: 27)).foregroundStyle(TVColors.pureWhite.opacity(0.74))
                    .accessibilityIdentifier("player.quality.current")
                Text("按 Menu 返回").font(.system(size: 25)).foregroundStyle(TVColors.pureWhite.opacity(0.84))
                Divider()
                ScrollView {
                    VStack(spacing: 14) {
                        ForEach(viewModel.qualityOptions, id: \.self) { quality in
                            let selected = quality == viewModel.requestedQuality
                            let focused = quality == focusedQuality
                            Button {
                                viewModel.restoreFocusTarget = .quality
                                isPresented = false
                                Task { await viewModel.changeQuality(quality) }
                            } label: {
                                HStack {
                                    Text(quality == 0 ? "自动（优先 1080P）" : PlaybackPlan.qualityLabel(quality))
                                        .font(.system(size: 29, weight: .bold))
                                    Spacer()
                                    Image(systemName: "checkmark.circle.fill").opacity(selected ? 1 : 0)
                                }
                                .padding(.horizontal, 24).padding(.vertical, 18)
                                .foregroundStyle(TVColors.pureWhite)
                                .background(
                                    Group {
                                        if focused || selected {
                                            TVLiquidGlassSurface(
                                                shape: RoundedRectangle(cornerRadius: 14, style: .continuous),
                                                variant: selected ? .prominent : .focused,
                                                isFocused: focused,
                                                isSelected: selected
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
                                .scaleEffect(focused ? TVTheme.defaultScale : 1.0)
                                .animation(TVTheme.focusSpringAnimation, value: focused)
                                .focusEffectDisabled()
                            }
                            .buttonStyle(TVZeroHighlightButtonStyle())
                            .focused($focusedQuality, equals: quality)
                            .accessibilityIdentifier("player.quality.option.\(quality)")
                            .focusEffectDisabled()
                        }
                    }.padding(6)
                }
                .scrollClipDisabled()
            }
            .padding(.horizontal, 40).padding(.vertical, 60)
            .frame(width: 680).frame(maxHeight: .infinity)
            .tvLiquidGlass(.overlay, cornerRadius: 28)
            .padding(.vertical, 24)
            .padding(.trailing, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .onExitCommand {
            viewModel.restoreFocusTarget = .quality
            isPresented = false
        }
        .task {
            focusedQuality = viewModel.qualityOptions.contains(viewModel.requestedQuality) ? viewModel.requestedQuality : 0
        }
    }
}

#Preview {
    TVQualitySelectionDrawer(
        viewModel: PlayerViewModel(
            drama: Drama(id: "1", title: "测试短剧", cover: "", episodes: 20, tags: []),
            allEpisodes: [],
            initialEpisodeIndex: 1
        ),
        isPresented: .constant(true)
    )
}
