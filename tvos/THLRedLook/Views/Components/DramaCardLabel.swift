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

                // 底部集数/热度角标
                VStack {
                    Spacer()
                    HStack {
                        Text(drama.displaySubtitle)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(TVColors.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(TVColors.black.opacity(0.75))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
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
            .shadow(color: effectiveFocused ? TVColors.clear : TVColors.cardShadow, radius: 10, x: 0, y: 4)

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
            RoundedRectangle(cornerRadius: 16)
                .fill(effectiveFocused ? TVColors.cardOverlayBg : TVColors.clear)
        )
        .tvFocusBorder(isFocused: effectiveFocused, cornerRadius: 16, scale: TVTheme.cardScale)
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
