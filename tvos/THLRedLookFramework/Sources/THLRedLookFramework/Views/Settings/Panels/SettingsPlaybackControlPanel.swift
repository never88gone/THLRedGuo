import SwiftUI

// MARK: - 视频控制设置面板
public struct SettingsPlaybackControlPanel: View {
    @ObservedObject private var store = LocalStore.shared
    @State private var noticeMessage: String? = nil

    public struct RateItem: Identifiable {
        public let rate: Double
        public let label: String
        public var id: Double { rate }
    }

    public let items: [RateItem] = [
        RateItem(rate: 0.75, label: "0.75x 慢速"),
        RateItem(rate: 1.0, label: "1.0x 标准"),
        RateItem(rate: 1.25, label: "1.25x 轻快"),
        RateItem(rate: 1.5, label: "1.5x 快速"),
        RateItem(rate: 2.0, label: "2.0x 超速")
    ]

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            headerView
            if let msg = noticeMessage {
                noticeView(text: msg)
            }
            appearanceCardView
            rateCardView
            remoteTouchCardView
            playerClockCardView
            tipsView
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var headerView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("外观与视频控制")
                .font(.system(size: 38, weight: .bold))
                .foregroundColor(TVColors.textPrimary)
            Text("切换深浅外观色调，并配置电视大屏端默认播放速率与遥控触控偏好。")
                .font(.system(size: 20))
                .foregroundColor(TVColors.textSecondary)
        }
    }

    private func noticeView(text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundColor(TVColors.successGreen)
            Text(text)
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(TVColors.textPrimary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(TVColors.successGreen.opacity(0.14))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(TVColors.successGreen.opacity(0.35), lineWidth: 1))
        .cornerRadius(12)
    }

    private var appearanceCardView: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("外观色调方案")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(TVColors.textPrimary)
                Spacer()
                Text("当前设置: \(store.appearanceMode.title)")
                    .font(.system(size: 16))
                    .foregroundColor(TVColors.textSecondary)
            }

            Text(store.appearanceMode.descriptionText)
                .font(.system(size: 16))
                .foregroundColor(TVColors.textSecondary)

            HStack(spacing: 16) {
                ForEach(TVAppearanceMode.allCases) { mode in
                    let isSelected = store.appearanceMode == mode
                    TVButton(
                        title: mode.shortTitle,
                        icon: isSelected ? "checkmark" : nil,
                        isProminent: isSelected,
                        accessibilityID: "settings.playback.appearance.\(mode.rawValue)"
                    ) {
                        selectAppearanceMode(mode)
                    }
                }
            }
        }
        .padding(24)
        .background(TVColors.surfaceCard)
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(TVColors.borderSubtle, lineWidth: 1))
        .cornerRadius(20)
    }

    private var rateCardView: some View {
        VStack(alignment: .leading, spacing: 20) {
            rateCardHeader
            rateCardDescription
            rateButtonsRow
        }
        .padding(24)
        .background(TVColors.surfaceCard)
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(TVColors.borderSubtle, lineWidth: 1))
        .cornerRadius(20)
    }

    private var rateCardHeader: some View {
        HStack {
            Text("默认视频播放速率")
                .font(.system(size: 24, weight: .bold))
                .foregroundColor(TVColors.textPrimary)
            Spacer()
            Text("当前设置: \(formattedRate)")
                .font(.system(size: 16))
                .foregroundColor(TVColors.textSecondary)
        }
    }

    private var rateCardDescription: some View {
        Text("选择进入视频播放后默认使用的起播倍速。设定后无论从剧集详情、推荐流或离线列表起播，均以此速率播放。")
            .font(.system(size: 16))
            .foregroundColor(TVColors.textSecondary)
    }

    private var rateButtonsRow: some View {
        HStack(spacing: 16) {
            ForEach(items) { item in
                PlaybackRateButton(
                    item: item,
                    isSelected: isRateSelected(item.rate)
                ) {
                    selectRate(item.rate, title: item.label)
                }
            }
        }
    }

    private func isRateSelected(_ rate: Double) -> Bool {
        abs(store.defaultPlaybackRate - rate) < 0.05
    }

    private var formattedRate: String {
        let r = store.defaultPlaybackRate
        if abs(r - 1.0) < 0.05 {
            return "1.0x (标准)"
        }
        return String(format: "%.2fx", r).replacingOccurrences(of: ".00", with: ".0")
    }

    private func selectRate(_ rate: Double, title: String) {
        store.setDefaultPlaybackRate(rate)
        showNotice("已设为 \(title)")
    }

    private func selectRemoteTouchBehavior(_ behavior: TVRemoteTapBehavior) {
        store.setRemoteTouchBehavior(behavior)
        showNotice("轻触 Select 区域已设为「\(behavior.title)」")
    }

    private func selectAppearanceMode(_ mode: TVAppearanceMode) {
        store.setAppearanceMode(mode)
        showNotice("外观色调已切换为「\(mode.title)」")
    }

    private func selectPlayerClock(_ enabled: Bool) {
        store.setShowPlayerClock(enabled)
        showNotice(enabled ? "播放器顶部时钟已开启" : "播放器顶部时钟已关闭")
    }

    private func showNotice(_ text: String) {
        withAnimation {
            noticeMessage = text
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            withAnimation {
                noticeMessage = nil
            }
        }
    }

    private var remoteTouchCardView: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("轻触 Select 区域行为")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(TVColors.textPrimary)
                Spacer()
                Text("当前设置: \(store.remoteTouchBehavior.title)")
                    .font(.system(size: 16))
                    .foregroundColor(TVColors.textSecondary)
            }

            Text(store.remoteTouchBehavior.descriptionText)
                .font(.system(size: 16))
                .foregroundColor(TVColors.textSecondary)

            HStack(spacing: 16) {
                ForEach(TVRemoteTapBehavior.allCases) { behavior in
                    let isSelected = store.remoteTouchBehavior == behavior
                    TVButton(
                        title: behavior.title,
                        icon: isSelected ? "checkmark" : nil,
                        isProminent: isSelected,
                        accessibilityID: "settings.playback.remoteTouch.\(behavior.rawValue)"
                    ) {
                        selectRemoteTouchBehavior(behavior)
                    }
                }
            }
        }
        .padding(24)
        .background(TVColors.surfaceCard)
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(TVColors.borderSubtle, lineWidth: 1))
        .cornerRadius(20)
    }

    private var playerClockCardView: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("播放器顶部时钟")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(TVColors.textPrimary)
                Spacer()
                Text("当前设置: \(store.showPlayerClock ? "已开启" : "已关闭")")
                    .font(.system(size: 16))
                    .foregroundColor(TVColors.textSecondary)
            }

            Text("开启后将在播放页面顶部中间常驻显示当前时间（HH:mm），无论控制条显示或隐藏均可随时查看，适合长时间观影时掌握时间。")
                .font(.system(size: 16))
                .foregroundColor(TVColors.textSecondary)

            HStack(spacing: 16) {
                TVButton(
                    title: "关闭",
                    icon: !store.showPlayerClock ? "checkmark" : nil,
                    isProminent: !store.showPlayerClock,
                    accessibilityID: "settings.playback.clock.off"
                ) {
                    selectPlayerClock(false)
                }

                TVButton(
                    title: "开启",
                    icon: store.showPlayerClock ? "checkmark" : nil,
                    isProminent: store.showPlayerClock,
                    accessibilityID: "settings.playback.clock.on"
                ) {
                    selectPlayerClock(true)
                }
            }
        }
        .padding(24)
        .background(TVColors.surfaceCard)
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(TVColors.borderSubtle, lineWidth: 1))
        .cornerRadius(20)
    }

    private var tipsView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("使用说明")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(TVColors.textPrimary)
            Text("• 全场景生效：无论是从首页分类选剧、搜索结果、排行榜，还是离线下载列表中点击播放，均自动以您设置的默认速率起播。\n• 临时调速：播放中仍可随时按遥控器向下呼出倍速抽屉临时切换速率，不影响全局默认偏好。\n• 轻触控制区：隐藏控制栏时轻触遥控器中心触控区可按此设定呼出控制栏或调整进度；物理按下 Select 键始终呼出完整控制栏。\n• 播放器顶部时钟：默认关闭；开启后在所有视频播放界面顶部中间常驻显示当前时间（HH:mm），无需退出画面即可查看。")
                .font(.system(size: 16))
                .foregroundColor(TVColors.textSecondary)
                .lineSpacing(6)
        }
        .padding(20)
        .background(TVColors.subtleSurface)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(TVColors.borderSubtle, lineWidth: 1))
        .cornerRadius(14)
    }
}

// MARK: - 倍速选项按钮组件
private struct PlaybackRateButton: View {
    let item: SettingsPlaybackControlPanel.RateItem
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        TVButton(
            title: item.label,
            icon: isSelected ? "checkmark" : nil,
            isProminent: isSelected,
            accessibilityID: "settings.playback.rate.\(item.rate)"
        ) {
            onSelect()
        }
    }
}

#Preview {
    ZStack {
        TVColors.background.ignoresSafeArea()
        SettingsPlaybackControlPanel()
            .padding(40)
    }
}
