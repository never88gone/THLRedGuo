import SwiftUI

struct TVEpisodeButtonLabel: View {
    let episode: Episode
    let isCurrent: Bool
    let externalFocused: Bool

    @Environment(\.isFocused) private var envIsFocused

    var isFocused: Bool {
        externalFocused || envIsFocused
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 3) {
                if isCurrent {
                    Image(systemName: "play.fill")
                        .font(.system(size: isFocused ? 13 : 11, weight: .bold))
                        .foregroundColor(isFocused ? TVColors.white : TVColors.playIconRed)
                }

                Text("\(episode.number)")
                    .font(.system(size: isFocused ? 28 : (isCurrent ? 24 : 22), weight: isFocused ? .heavy : (isCurrent ? .bold : .semibold)))
                    .foregroundColor(textColor)

                if episode.vip {
                    Text("VIP")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundColor(vipTextColor)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(vipBackgroundView)
                        .clipShape(Capsule())
                }
            }
            .frame(maxWidth: .infinity, minHeight: 74)

            if isCurrent && !isFocused {
                Circle()
                    .fill(TVColors.red)
                    .frame(width: 8, height: 8)
                    .padding(8)
            }
        }
        .background(
            Group {
                if isFocused {
                    TVLiquidGlassSurface(
                        shape: RoundedRectangle(cornerRadius: 14, style: .continuous),
                        variant: isCurrent ? .prominent : .focused,
                        isFocused: true,
                        isSelected: isCurrent
                    )
                } else {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(isCurrent ? TVColors.primary.opacity(0.14) : TVColors.subtleSurfaceHigh)
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(isCurrent ? TVColors.primary.opacity(0.65) : TVColors.borderSubtle, lineWidth: isCurrent ? 1.5 : 0.85)
                        )
                }
            }
        )
        .shadow(
            color: isFocused ? (isCurrent ? TVColors.glassGlowFocused : TVTheme.focusedShadowColor) : .clear,
            radius: isFocused ? 14 : 0,
            x: 0,
            y: isFocused ? 4 : 0
        )
        .scaleEffect(isFocused ? 1.07 : 1.0)
        .animation(TVTheme.focusSpringAnimation, value: isFocused)
        .padding(.horizontal, 2)
        .padding(.vertical, 2)
    }

    private var textColor: Color {
        if isFocused {
            return isCurrent ? TVColors.pureWhite : TVColors.textPrimary
        }
        if isCurrent {
            return TVColors.playIconRed
        }
        return TVColors.textPrimary
    }

    private var vipTextColor: Color {
        if isFocused {
            return isCurrent ? TVColors.yellow : TVColors.vipAccent
        }
        return TVColors.vipAccent
    }

    private var vipBackgroundView: some View {
        if isFocused {
            return isCurrent ? TVColors.tagBackground : TVColors.focusedTagBackground
        }
        return TVColors.tagBackground
    }
}

#Preview {
    TVEpisodeButtonLabel(
        episode: Episode(id: "ep1", title: "第 1 集", number: 1, vip: true),
        isCurrent: true,
        externalFocused: false
    )
    .frame(width: 90, height: 75)
    .background(TVColors.background)
}
