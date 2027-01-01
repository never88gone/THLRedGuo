import SwiftUI

struct DramaDetailUpcomingNoticeCard: View {
    let detail: DramaDetail
    let subscribed: Bool
    let loggedIn: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 16) {
                Image(systemName: subscribed ? "bell.badge.fill" : "calendar.badge.clock")
                    .font(.system(size: 36))
                    .foregroundColor(TVColors.primary)
                VStack(alignment: .leading, spacing: 6) {
                    Text("待上线 · 敬请期待")
                        .font(.title2.bold())
                        .foregroundColor(TVColors.textPrimary)
                    Text("当前剧集尚未正式上线，暂无可播放正片。点击上方「\(subscribed ? "已预约" : "立即预约")」关注开播动态。")
                        .font(.callout)
                        .foregroundColor(TVColors.secondary)
                }
            }
            HStack(spacing: 24) {
                if !detail.drama.onlineDate.isEmpty {
                    Label("预计上线：\(detail.drama.onlineDate)", systemImage: "clock")
                        .font(.callout)
                        .foregroundColor(TVColors.textPrimary)
                }
                if !detail.drama.heat.isEmpty {
                    Label("预约热度：\(detail.drama.formattedHeat)", systemImage: "flame.fill")
                        .font(.callout)
                        .foregroundColor(TVColors.orange)
                }
                if loggedIn {
                    Label(subscribed ? "状态：已预约" : "状态：未预约", systemImage: subscribed ? "checkmark.circle.fill" : "bell")
                        .font(.callout)
                        .foregroundColor(subscribed ? TVColors.green : TVColors.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(28)
        .background(
            RoundedRectangle(cornerRadius: 20)
                .fill(TVColors.detailCardBg)
                .overlay(
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(TVColors.borderMedium, lineWidth: 1)
                )
        )
        .accessibilityIdentifier("detail.upcomingCard")
    }
}

struct DramaDetailEpisodeSkeletonView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("选集播放")
                .font(.title2)
                .bold()
                .foregroundColor(TVColors.textSecondary)

            HStack(spacing: 16) {
                ForEach(1...8, id: \.self) { idx in
                    RoundedRectangle(cornerRadius: 12)
                        .fill(TVColors.subtleSurfaceHigh)
                        .frame(width: 86, height: 64)
                        .overlay(
                            Text("\(idx)")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundColor(TVColors.textMuted)
                        )
                }
            }
            .padding(.top, 6)
        }
        .padding(.top, 12)
    }
}

struct DramaDetailStatusToast: View {
    let icon: String
    let iconColor: Color
    let text: String
    let onAutoHide: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 24))
                .foregroundColor(iconColor)
            Text(text)
                .font(.system(size: 20, weight: .medium))
                .foregroundColor(TVColors.textPrimary)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 18)
        .background(
            Capsule()
                .fill(TVColors.detailCardBg.opacity(0.95))
                .overlay(Capsule().stroke(TVColors.borderMedium, lineWidth: 1))
                .shadow(color: TVColors.cardShadow, radius: 10, y: 5)
        )
        .padding(.bottom, 60)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                withAnimation(.easeOut) {
                    onAutoHide()
                }
            }
        }
    }
}
