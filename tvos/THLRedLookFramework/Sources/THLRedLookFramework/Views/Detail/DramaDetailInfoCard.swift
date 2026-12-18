import SwiftUI

struct DramaDetailInfoCard: View {
    let drama: Drama
    let appearAnimation: Bool
    @Binding var isDescriptionExpanded: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 40) {
            // 封面海报：沉浸式电影级入场过渡动画（从列表小卡片尺度向上升腾展开）
            PosterArtworkView(drama: drama, cornerRadius: 16)
                .frame(width: 220, height: 320)
                .clipped()
                .shadow(
                    color: TVColors.cardShadow,
                    radius: appearAnimation ? 24 : 6,
                    x: 0,
                    y: appearAnimation ? 12 : 3
                )
                .scaleEffect(appearAnimation ? 1.0 : 0.72)
                .offset(y: appearAnimation ? 0 : 36)
                .animation(.spring(response: 0.52, dampingFraction: 0.75, blendDuration: 0.2), value: appearAnimation)

            // 标题、标签、简介与动作（紧随封面海报自然错峰滑入）
            VStack(alignment: .leading, spacing: 18) {
                Text(drama.title)
                    .font(.system(size: 40, weight: .bold))
                    .foregroundColor(TVColors.textPrimary)

                HStack(spacing: 12) {
                    if !drama.releaseLabel.isEmpty {
                        Text(drama.releaseLabel)
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(TVColors.pureWhite)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(TVColors.primary)
                            .clipShape(Capsule())
                    }

                    if !drama.heat.isEmpty {
                        Text("热度：\(drama.formattedHeat)")
                            .font(.subheadline)
                            .foregroundColor(TVColors.secondary)
                    }

                    if !drama.onlineDate.isEmpty {
                        Text("上线：\(drama.onlineDate)")
                            .font(.subheadline)
                            .foregroundColor(TVColors.secondary)
                    }
                }

                // 简介
                if !drama.description.isEmpty {
                    Text(drama.description)
                        .font(.body)
                        .foregroundColor(TVColors.textSecondary)
                        .lineLimit(isDescriptionExpanded ? nil : 3)
                        .onTapGesture {
                            withAnimation {
                                isDescriptionExpanded.toggle()
                            }
                        }
                }
            }
        }
    }
}

#Preview {
    DramaDetailInfoCard(
        drama: Drama(id: "d1", title: "测试短剧", description: "这是短剧简介测试内容", cover: "", episodes: 80),
        appearAnimation: true,
        isDescriptionExpanded: .constant(false)
    )
    .background(TVColors.background)
}
