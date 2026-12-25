import SwiftUI

struct TVSeasonCapsuleCardLabel: View {
    let item: SeasonItem
    let externalFocused: Bool

    @Environment(\.isFocused) private var envIsFocused

    var isFocused: Bool {
        externalFocused || envIsFocused
    }

    var body: some View {
        HStack(spacing: 12) {
            // 小海报缩略图（36x50，圆角 6，内含 PosterArtworkView）
            PosterArtworkView(drama: item.drama, cornerRadius: 6)
                .frame(width: 36, height: 50)
                .clipped()
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(isFocused ? (item.isCurrent ? TVColors.pureWhite : TVTheme.focusedBorderColor) : TVColors.borderSubtle, lineWidth: 1)
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.system(size: isFocused ? 19 : 18, weight: .bold))
                    .foregroundColor(titleColor)

                if item.isCurrent {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(isFocused ? TVColors.pureWhite : TVColors.red)
                            .frame(width: 6, height: 6)
                        Text("当前播放")
                            .font(.system(size: 13, weight: .heavy))
                            .foregroundColor(isFocused ? TVColors.pureWhite : TVColors.activeRedHighlight)
                    }
                } else {
                    Text(item.drama.releaseLabel)
                        .font(.system(size: 13, weight: isFocused ? .semibold : .regular))
                        .foregroundColor(subTitleColor)
                }
            }
            .padding(.trailing, 10)
        }
        .padding(.horizontal, isFocused ? 12 : 10)
        .padding(.vertical, isFocused ? 8 : 6)
        .background(
            Group {
                if isFocused {
                    TVLiquidGlassSurface(
                        shape: RoundedRectangle(cornerRadius: 12, style: .continuous),
                        variant: item.isCurrent ? .prominent : .focused,
                        isFocused: true,
                        isSelected: item.isCurrent
                    )
                } else {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(item.isCurrent ? TVColors.primary.opacity(0.14) : TVColors.subtleSurfaceHigh)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(item.isCurrent ? TVColors.primary.opacity(0.65) : TVColors.borderSubtle, lineWidth: item.isCurrent ? 1.5 : 0.85)
                        )
                }
            }
        )
        .shadow(
            color: isFocused ? (item.isCurrent ? TVColors.glassGlowFocused : TVTheme.focusedShadowColor) : .clear,
            radius: isFocused ? 12 : 0,
            x: 0,
            y: isFocused ? 4 : 0
        )
        .scaleEffect(isFocused ? 1.06 : 1.0)
        .animation(TVTheme.focusSpringAnimation, value: isFocused)
    }

    private var titleColor: Color {
        if isFocused {
            return item.isCurrent ? TVColors.pureWhite : TVColors.textPrimary
        }
        return TVColors.textPrimary
    }

    private var subTitleColor: Color {
        if isFocused {
            return item.isCurrent ? TVColors.pureWhite.opacity(0.9) : TVColors.textSecondary
        }
        return TVColors.textSecondary
    }
}

#Preview {
    TVSeasonCapsuleCardLabel(
        item: SeasonItem(drama: Drama(id: "d1", title: "第一季", cover: "", episodes: 50), seasonNumber: 1, title: "第一季", isCurrent: true),
        externalFocused: false
    )
    .background(TVColors.background)
}
