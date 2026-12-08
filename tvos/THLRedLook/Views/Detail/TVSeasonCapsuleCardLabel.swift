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
        .background(backgroundView)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(borderStrokeColor, lineWidth: borderWidth)
        )
        .scaleEffect(isFocused ? 1.06 : 1.0)
        .shadow(color: shadowColor, radius: shadowRadius, y: isFocused ? 4 : 0)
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

    private var borderStrokeColor: Color {
        if isFocused {
            return item.isCurrent ? TVColors.pureWhite : TVTheme.focusedBorderColor
        }
        if item.isCurrent {
            return TVColors.red.opacity(0.85)
        }
        return TVColors.borderMedium
    }

    private var borderWidth: CGFloat {
        if isFocused {
            return 3.0
        }
        if item.isCurrent {
            return 2.0
        }
        return 1.0
    }

    private var shadowColor: Color {
        if isFocused {
            return item.isCurrent ? TVColors.red.opacity(0.85) : TVTheme.focusedShadowColor
        }
        if item.isCurrent {
            return TVColors.red.opacity(0.4)
        }
        return TVColors.clear
    }

    private var shadowRadius: CGFloat {
        if isFocused {
            return 16.0
        }
        if item.isCurrent {
            return 8.0
        }
        return 0
    }

    @ViewBuilder
    private var backgroundView: some View {
        if isFocused {
            if item.isCurrent {
                TVColors.episodeActiveGradient
            } else {
                TVColors.surfaceFocused
            }
        } else {
            if item.isCurrent {
                TVColors.red.opacity(0.25)
            } else {
                TVTheme.surfaceCard
            }
        }
    }
}

#Preview {
    TVSeasonCapsuleCardLabel(
        item: SeasonItem(drama: Drama(id: "d1", title: "第一季", cover: "", episodes: 50), seasonNumber: 1, title: "第一季", isCurrent: true),
        externalFocused: false
    )
    .background(TVColors.background)
}
