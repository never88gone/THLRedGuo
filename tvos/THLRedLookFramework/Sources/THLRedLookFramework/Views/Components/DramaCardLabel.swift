import SwiftUI

struct DramaCardLabel: View {
    let drama: Drama
    let externalFocused: Bool
    let watchProgress: Double?
    let progressText: String?
    let forceFocused: Bool

    @Environment(\.isFocused) private var envIsFocused

    var effectiveFocused: Bool {
        externalFocused || forceFocused || envIsFocused
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                // 高质感海报渲染
                PosterArtworkView(drama: drama, cornerRadius: 12)

                // VIP 徽章
                if drama.isVIP {
                    Text("VIP")
                        .font(.system(size: 16, weight: .black))
                        .foregroundColor(TVColors.black)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(TVColors.yellow)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .padding(8)
                }

                VStack {
                    Spacer()
                    HStack {
                        Text(drama.displaySubtitle)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(TVColors.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(TVColors.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        Spacer()
                    }
                    .padding(8)
                }

                // 进度条指示
                if let progress = watchProgress, progress > 0 {
                    VStack {
                        Spacer()
                        ProgressView(value: progress)
                            .progressViewStyle(LinearProgressViewStyle(tint: TVTheme.primary))
                            .frame(height: 5)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(effectiveFocused ? TVColors.clear : TVColors.borderSubtle, lineWidth: 0.8)
            )

            // 剧集标题与进度文字（完整包裹在卡片边框内）
            VStack(alignment: .leading, spacing: 6) {
                Text(drama.title)
                    .font(.system(size: effectiveFocused ? 26 : 24, weight: effectiveFocused ? .heavy : .bold))
                    .foregroundColor(TVColors.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(height: 68, alignment: .topLeading)

                if let pt = progressText {
                    Text(pt)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(effectiveFocused ? TVTheme.primary : TVTheme.textMuted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
        }
        .padding(6)
        .background(
            Group {
                if effectiveFocused {
                    TVLiquidGlassSurface(
                        shape: RoundedRectangle(cornerRadius: 16, style: .continuous),
                        variant: .focused,
                        isFocused: true,
                        isSelected: false
                    )
                } else {
                    Color.clear
                }
            }
        )
        .shadow(
            color: effectiveFocused ? TVTheme.focusedShadowColor : .clear,
            radius: effectiveFocused ? TVTheme.focusedShadowRadius : 0,
            x: 0,
            y: effectiveFocused ? 6 : 0
        )
        .scaleEffect(effectiveFocused ? TVTheme.cardScale : 1.0)
        .animation(TVTheme.focusSpringAnimation, value: effectiveFocused)
        .focusEffectDisabled()
    }
}

#Preview {
    DramaCardLabel(
        drama: Drama(id: "preview_1", title: "示例短剧标题", cover: "", episodes: 80),
        externalFocused: false,
        watchProgress: 0.5,
        progressText: "看至第 40 集",
        forceFocused: false
    )
    .frame(width: 260, height: 380)
    .background(TVColors.background)
}
