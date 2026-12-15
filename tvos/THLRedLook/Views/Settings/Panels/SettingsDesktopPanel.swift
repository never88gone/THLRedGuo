import SwiftUI
import THLTVTopShelf
import UIKit

// MARK: - 桌面图标与 Top Shelf 配置面板
public struct SettingsDesktopPanel: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var store = LocalStore.shared

    @State private var currentIconName: String? = UIApplication.shared.alternateIconName
    @State private var activeSelection: THLTVTopShelfSelection?
    @State private var showingTopShelfPicker = false
    @State private var statusMessage: String?
    @State private var isErrorStatus = false
    @FocusState private var focusedIconOptionId: String?

    private struct DesktopIconOption: Identifiable {
        let id: String
        let iconName: String?
        let title: String
        let subtitle: String
        let previewAssetName: String
    }

    private var isAppStoreEdition: Bool {
        Bundle.main.bundleIdentifier == "com.never88gone.thlredhaw"
    }

    private var keychainAccessGroup: String {
        TopShelfKeychainAccessGroupResolver.resolve(
            sharedSuffix: isAppStoreEdition
                ? "com.never88gone.thlredhaw.topshelf.shared"
                : "com.never88gone.redlook.topshelf.shared"
        )
    }

    private var urlScheme: String {
        isAppStoreEdition ? "thlredhaw" : "thlredlook"
    }

    private var defaultPreviewAsset: String {
        isAppStoreEdition ? "IconPreviewDefault" : "IconPreviewDefaultTF"
    }

    private var iconOptions: [DesktopIconOption] {
        [
            DesktopIconOption(
                id: "default",
                iconName: nil,
                title: "默认主图标",
                subtitle: isAppStoreEdition ? "经典霓虹糖葫芦" : "TestFlight 专属标记",
                previewAssetName: defaultPreviewAsset
            ),
            DesktopIconOption(
                id: "AppIconAltNeonGlass",
                iconName: "AppIconAltNeonGlass",
                title: "流光幻彩玻璃",
                subtitle: "来自 THLTVTopShelf 图库",
                previewAssetName: "IconPreviewNeonGlass"
            ),
            DesktopIconOption(
                id: "AppIconAltEmerald",
                iconName: "AppIconAltEmerald",
                title: "翡翠琉璃糖葫芦",
                subtitle: "来自 THLTVTopShelf 图库",
                previewAssetName: "IconPreviewEmerald"
            ),
        ]
    }

    private var pickerTheme: THLTVTopShelfTheme {
        let style: UIUserInterfaceStyle = colorScheme == .light ? .light : .dark
        let accent = UIColor(TVColors.primary).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        let bg = UIColor(TVColors.background).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        let secondaryBg = UIColor(TVColors.surfaceDark).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        let cardBg = UIColor(TVColors.surfaceCard).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        let cardFocused = UIColor(TVColors.surfaceFocused).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        let textPrimary = UIColor(TVColors.textPrimary).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        let textSecondary = UIColor(TVColors.textSecondary).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        let border = UIColor(TVColors.borderSubtle).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))

        return THLTVTopShelfTheme(
            backgroundColor: bg,
            secondaryBackgroundColor: secondaryBg,
            cardBackgroundColor: cardBg,
            cardFocusedBackgroundColor: cardFocused,
            primaryTextColor: textPrimary,
            secondaryTextColor: textSecondary,
            accentColor: accent,
            accentTextColor: .white,
            borderColor: border,
            focusedBorderColor: colorScheme == .light ? accent : UIColor.white.withAlphaComponent(0.92),
            badgeBackgroundColor: accent.withAlphaComponent(0.16),
            badgeTextColor: colorScheme == .light ? accent : .white,
            buttonBackgroundColor: accent,
            buttonFocusedBackgroundColor: colorScheme == .light ? textPrimary : .white,
            buttonTextColor: .white,
            buttonFocusedTextColor: colorScheme == .light ? .white : UIColor(red: 0.06, green: 0.08, blue: 0.12, alpha: 1.0),
            secondaryButtonBackgroundColor: cardFocused,
            secondaryButtonFocusedBackgroundColor: colorScheme == .light ? textPrimary : .white,
            chipBackgroundColor: cardBg,
            chipSelectedBackgroundColor: accent.withAlphaComponent(0.20),
            chipFocusedBackgroundColor: colorScheme == .light ? textPrimary : .white,
            chipFocusedTextColor: colorScheme == .light ? .white : UIColor(red: 0.06, green: 0.08, blue: 0.12, alpha: 1.0),
            previewContainerBackgroundColor: secondaryBg,
            previewScreenBackgroundColor: bg
        )
    }

    private var topShelfConfiguration: THLTVTopShelfConfiguration {
        THLTVTopShelfConfiguration(
            keychainAccessGroup: keychainAccessGroup,
            appDisplayName: "糖葫芦Haw",
            urlScheme: urlScheme,
            pageTitle: "桌面 Top Shelf 配置",
            pageSubtitle: "默认可使用 App 原版，或随时选用内置 21 套糖葫芦系列风格并立即生效",
            defaultSectionTitle: "糖葫芦精选",
            theme: pickerTheme,
            originalTopShelfPreviewImageName: "OriginalTopShelfPreview",
            includeBuiltInPresets: true,
            maxSelectedItems: 10
        ) { saved in
            activeSelection = saved
            isErrorStatus = false
            statusMessage = "已保存并应用「\(saved.style.displayName)」Top Shelf"
        }
    }

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            headerView

            if let msg = statusMessage {
                statusBanner(text: msg, isError: isErrorStatus)
            }

            topShelfCardView
            appIconCardView
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            currentIconName = UIApplication.shared.alternateIconName
            activeSelection = THLTVTopShelfManager.currentSelection(
                keychainAccessGroup: keychainAccessGroup
            )
        }
        .thlTVTopShelfPicker(
            isPresented: $showingTopShelfPicker,
            configuration: topShelfConfiguration
        )
    }

    private var headerView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("桌面与图标")
                .font(.system(size: 38, weight: .bold))
                .foregroundColor(TVColors.textPrimary)
            Text("默认保留原版桌面图标与 Top Shelf，您也可按需选用 THLTVTopShelf 提供的多种糖葫芦主题风格。")
                .font(.system(size: 20))
                .foregroundColor(TVColors.textSecondary)
        }
    }

    private func statusBanner(text: String, isError: Bool) -> some View {
        let tint = isError ? TVColors.primary : TVColors.successGreen
        return HStack(spacing: 12) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundColor(tint)
            Text(text)
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(TVColors.textPrimary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(tint.opacity(0.14))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(tint.opacity(0.35), lineWidth: 1))
        .cornerRadius(12)
    }

    private var topShelfCardView: some View {
        let styleText = activeSelection?.style.displayName ?? "使用 App 原版"
        let shapeText: String = {
            guard let sel = activeSelection, sel.style != .appOriginal else { return "原生静态大图" }
            return sel.imageShape.displayName
        }()
        let itemText: String = {
            guard let sel = activeSelection, sel.style != .appOriginal else { return "原版默认" }
            return "\(sel.selectedItems.count) 项精选"
        }()

        return VStack(alignment: .leading, spacing: 22) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Apple TV 桌面 Top Shelf")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundColor(TVColors.textPrimary)
                    Text("聚焦桌面图标上方时展示的大幅海报与推荐横幅，支持切回「使用 App 原版」。")
                        .font(.system(size: 16))
                        .foregroundColor(TVColors.textSecondary)
                }
                Spacer()
                Text(styleText)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(TVColors.primary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(TVColors.primary.opacity(0.14))
                    .cornerRadius(10)
            }

            HStack(spacing: 32) {
                metricBadge(title: "当前模式", value: styleText)
                metricBadge(title: "画面比例", value: shapeText)
                metricBadge(title: "展示条目", value: itemText)
            }

            HStack(spacing: 18) {
                TVButton(
                    title: "配置 Top Shelf 与封面",
                    icon: "sparkles.tv.fill",
                    isProminent: true,
                    accessibilityID: "settings.desktop.openTopShelfPicker"
                ) {
                    showingTopShelfPicker = true
                }

                TVButton(
                    title: "刷新系统桌面",
                    icon: "arrow.clockwise",
                    isProminent: false,
                    accessibilityID: "settings.desktop.refreshTopShelf"
                ) {
                    THLTVTopShelfManager.notifySystemTopShelfChanged()
                    isErrorStatus = false
                    statusMessage = "已请求系统刷新 Apple TV 桌面 Top Shelf 显示"
                }
            }
        }
        .padding(24)
        .background(TVColors.surfaceCard)
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(TVColors.borderSubtle, lineWidth: 1))
        .cornerRadius(20)
    }

    private func metricBadge(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 14))
                .foregroundColor(TVColors.textSecondary)
            Text(value)
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(TVColors.textPrimary)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(TVColors.subtleSurfaceHigh)
        .cornerRadius(12)
    }

    private var appIconCardView: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Apple TV 桌面图标")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundColor(TVColors.textPrimary)
                    Text("默认使用原始应用图标，您也可以随时切换为 THLTVTopShelf 内置糖葫芦玻璃图标。")
                        .font(.system(size: 16))
                        .foregroundColor(TVColors.textSecondary)
                }
                Spacer()
                Text(currentIconLabel)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(TVColors.textSecondary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 28) {
                    ForEach(iconOptions) { option in
                        let isSelected = currentIconName == option.iconName
                        let isFocused = focusedIconOptionId == option.id
                        Button {
                            applyAlternateIcon(option)
                        } label: {
                            VStack(alignment: .leading, spacing: 12) {
                                Image(option.previewAssetName)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(width: 280, height: 168)
                                    .clipped()
                                    .cornerRadius(14)

                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(option.title)
                                            .font(.system(size: 20, weight: .bold))
                                            .foregroundColor(TVColors.textPrimary)
                                        Text(option.subtitle)
                                            .font(.system(size: 14))
                                            .foregroundColor(TVColors.textSecondary)
                                    }
                                    Spacer()
                                    if isSelected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 24))
                                            .foregroundColor(TVColors.primary)
                                    }
                                }
                            }
                            .padding(16)
                            .frame(width: 312, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .fill(isFocused ? TVColors.surfaceFocused : TVColors.subtleSurfaceHigh)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .stroke(
                                        isFocused
                                            ? TVColors.primary
                                            : (isSelected ? TVColors.primary.opacity(0.65) : TVColors.borderSubtle),
                                        lineWidth: isFocused ? 3.5 : (isSelected ? 2 : 1)
                                    )
                            )
                            .scaleEffect(isFocused ? 1.05 : 1.0)
                            .shadow(
                                color: isFocused ? TVColors.primary.opacity(0.45) : TVColors.cardShadow,
                                radius: isFocused ? 16 : 6,
                                x: 0,
                                y: isFocused ? 6 : 2
                            )
                            .animation(TVTheme.focusSpringAnimation, value: isFocused)
                        }
                        .buttonStyle(TVZeroHighlightButtonStyle())
                        .focusEffectDisabled()
                        .focused($focusedIconOptionId, equals: option.id)
                        .accessibilityIdentifier("settings.desktop.icon.\(option.id)")
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 24)
            }
        }
        .padding(24)
        .background(TVColors.surfaceCard)
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(TVColors.borderSubtle, lineWidth: 1))
        .cornerRadius(20)
    }

    private var currentIconLabel: String {
        if let active = iconOptions.first(where: { $0.iconName == currentIconName }) {
            return "当前图标: \(active.title)"
        }
        return "当前图标: 默认主图标"
    }

    private func applyAlternateIcon(_ option: DesktopIconOption) {
        guard UIApplication.shared.supportsAlternateIcons else {
            isErrorStatus = true
            statusMessage = "当前系统环境不支持更换备用桌面图标"
            return
        }
        UIApplication.shared.setAlternateIconName(option.iconName) { error in
            DispatchQueue.main.async {
                if let error {
                    isErrorStatus = true
                    statusMessage = "切换图标失败：\(error.localizedDescription)"
                } else {
                    currentIconName = option.iconName
                    isErrorStatus = false
                    statusMessage = "桌面图标已切换为「\(option.title)」，返回主屏幕即可查看"
                }
            }
        }
    }
}
