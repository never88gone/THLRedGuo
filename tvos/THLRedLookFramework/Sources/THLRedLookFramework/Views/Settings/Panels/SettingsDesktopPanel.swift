import SwiftUI
import THLTVTopShelf
import UIKit

// MARK: - 桌面图标与 Top Shelf 配置面板
public struct SettingsDesktopPanel: View {
    @Environment(\.colorScheme) private var colorScheme

    @State private var currentIconName: String? = UIApplication.shared.alternateIconName
    @State private var activeSelection: THLTVTopShelfSelection?
    @State private var showingAppIconPicker = false
    @State private var showingTopShelfPicker = false
    @State private var statusMessage: String?
    @State private var isErrorStatus = false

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

    private var appIconOptions: [THLTVAppIconOption] {
        if isAppStoreEdition {
            return [
                THLTVAppIconOption(
                    id: "icon.host_default",
                    title: "默认主图标",
                    subtitle: "极简白线搭配品牌红果标志",
                    alternateIconName: nil,
                    previewImageName: "IconPreviewDefault"
                ),
                THLTVAppIconOption(
                    id: "icon.ocean_night",
                    title: "深海夜视青蓝",
                    subtitle: "极简白线搭配深海夜幕护眼蓝调",
                    alternateIconName: "AppIconAltNeonGlass",
                    previewImageName: "IconPreviewNeonGlass"
                )
            ]
        }

        var options: [THLTVAppIconOption] = [
            THLTVAppIconOption(
                id: "icon.host_default",
                title: "默认主图标（TF 版）",
                subtitle: "TestFlight 专属标记",
                alternateIconName: nil,
                previewImageName: defaultPreviewAsset
            ),
            THLTVAppIconOption(
                id: "icon.neon_glass",
                title: "流光幻彩玻璃",
                subtitle: "紫蓝渐变立体流光糖葫芦",
                alternateIconName: "AppIconAltNeonGlass",
                previewImageName: "IconPreviewNeonGlass",
                bundledPreviewImageName: "icon_preview_primary.jpg"
            )
        ]
        options.append(
            contentsOf: THLTVAppIconBuiltInCatalog.builtInDemoOptions().filter {
                $0.alternateIconName != nil
            }
        )
        return options
    }

    private var appStoreTopShelfItems: [THLTVTopShelfItem] {
        [
            THLTVTopShelfItem(
                id: "eyecare.aurora",
                title: "晨曦护眼视界",
                subtitle: "柔和极光渐变 · 舒适大屏护眼观感",
                artworkStyle: .auroraCinema,
                symbolName: "eye.fill",
                deepLinkPath: "\(urlScheme)://topshelf/item/eyecare.aurora",
                playActionPath: "\(urlScheme)://topshelf/play/eyecare.aurora",
                isBuiltIn: true
            ),
            THLTVTopShelfItem(
                id: "eyecare.midnight",
                title: "静谧夜视暗调",
                subtitle: "低照度深夜氛围 · 缓解夜间屏幕眩光",
                artworkStyle: .midnightStar,
                symbolName: "moon.stars.fill",
                deepLinkPath: "\(urlScheme)://topshelf/item/eyecare.midnight",
                playActionPath: "\(urlScheme)://topshelf/play/eyecare.midnight",
                isBuiltIn: true
            ),
            THLTVTopShelfItem(
                id: "eyecare.warm",
                title: "暖光暗幕护眼",
                subtitle: "沉稳柔和暖调 · 营造舒适客厅环境",
                artworkStyle: .goldenStage,
                symbolName: "sun.max.fill",
                deepLinkPath: "\(urlScheme)://topshelf/item/eyecare.warm",
                playActionPath: "\(urlScheme)://topshelf/play/eyecare.warm",
                isBuiltIn: true
            ),
            THLTVTopShelfItem(
                id: "eyecare.minimal",
                title: "极简对数几何",
                subtitle: "克制灰阶留白 · 专注标准视力校准",
                artworkStyle: .minimalGeo,
                symbolName: "ruler.fill",
                deepLinkPath: "\(urlScheme)://topshelf/item/eyecare.minimal",
                playActionPath: "\(urlScheme)://topshelf/play/eyecare.minimal",
                isBuiltIn: true
            )
        ]
    }

    private var currentIconOption: THLTVAppIconOption {
        if let matched = appIconOptions.first(where: { $0.alternateIconName == currentIconName }) {
            return matched
        }
        return appIconOptions[0]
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
        let isLight = (colorScheme == .light)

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
            focusedBorderColor: isLight ? accent : UIColor.white.withAlphaComponent(0.92),
            badgeBackgroundColor: accent.withAlphaComponent(0.16),
            badgeTextColor: isLight ? accent : .white,
            buttonBackgroundColor: accent,
            buttonFocusedBackgroundColor: isLight ? textPrimary : .white,
            buttonTextColor: .white,
            buttonFocusedTextColor: isLight ? .white : UIColor(red: 0.06, green: 0.08, blue: 0.12, alpha: 1.0),
            secondaryButtonBackgroundColor: cardFocused,
            secondaryButtonFocusedBackgroundColor: isLight ? textPrimary : .white,
            chipBackgroundColor: cardBg,
            chipSelectedBackgroundColor: accent.withAlphaComponent(0.20),
            chipFocusedBackgroundColor: isLight ? textPrimary : .white,
            chipFocusedTextColor: isLight ? .white : UIColor(red: 0.06, green: 0.08, blue: 0.12, alpha: 1.0),
            shadowColor: UIColor.black.withAlphaComponent(isLight ? 0.22 : 0.58),
            previewContainerBackgroundColor: secondaryBg,
            previewScreenBackgroundColor: UIColor(red: 0.04, green: 0.05, blue: 0.08, alpha: 1.0),
            dividerColor: border,
            toastBackgroundColor: isLight
                ? UIColor(red: 0.86, green: 0.96, blue: 0.90, alpha: 0.98)
                : UIColor(red: 0.12, green: 0.28, blue: 0.20, alpha: 0.95),
            orderBadgeBackgroundColor: accent.withAlphaComponent(0.96),
            warningTextColor: isLight
                ? UIColor(red: 0.72, green: 0.42, blue: 0.00, alpha: 1.0)
                : UIColor(red: 1.00, green: 0.78, blue: 0.28, alpha: 1.0),
            inputFieldBackgroundColor: secondaryBg
        )
    }

    private var topShelfConfiguration: THLTVTopShelfConfiguration {
        THLTVTopShelfConfiguration(
            keychainAccessGroup: keychainAccessGroup,
            appDisplayName: THLRedLookSDK.configuration.appDisplayName,
            urlScheme: urlScheme,
            pageTitle: "自定义桌面 Top Shelf",
            pageSubtitle: "先选顶部展示风格，再点选下方卡片（可多选轮播），点选后自动保存生效",
            appIconPageTitle: "选择 App 图标",
            appIconPageSubtitle: "点击任意图标即可立即切换并保存桌面应用图标",
            defaultSectionTitle: "糖葫芦精选",
            defaultStyle: .carousel,
            theme: pickerTheme,
            originalTopShelfPreviewImageName: "OriginalTopShelfPreview",
            customItems: isAppStoreEdition ? appStoreTopShelfItems : [],
            includeBuiltInPresets: !isAppStoreEdition,
            appIconOptions: appIconOptions,
            maxSelectedItems: 10,
            onSelectionSaved: { saved in
                activeSelection = saved
                isErrorStatus = false
                if saved.style == .appOriginal {
                    statusMessage = "已切换并保存为「App 原版 Top Shelf」"
                } else if saved.selectedItems.count > 1, let firstTitle = saved.selectedItems.first?.title {
                    statusMessage = "已保存并应用「\(firstTitle) 等 \(saved.selectedItems.count) 项」Top Shelf"
                } else if let selectedTitle = saved.selectedItems.first?.title {
                    statusMessage = "已保存并应用「\(selectedTitle)」Top Shelf"
                } else {
                    statusMessage = "已保存并应用「\(saved.style.displayName)」Top Shelf"
                }
            },
            onAppIconChanged: { icon in
                currentIconName = icon.alternateIconName
                isErrorStatus = false
                statusMessage = "桌面图标已切换为「\(icon.title)」，返回主屏幕即可查看"
            }
        )
    }

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            headerView

            if let msg = statusMessage {
                statusBanner(text: msg, isError: isErrorStatus)
            }

            appIconCardView
            topShelfCardView
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            currentIconName = UIApplication.shared.alternateIconName
            activeSelection = THLTVTopShelfManager.currentSelection(
                keychainAccessGroup: keychainAccessGroup
            )
        }
        .thlTVAppIconPicker(
            isPresented: $showingAppIconPicker,
            configuration: topShelfConfiguration
        )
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
            Text("默认保留原版桌面图标与 Top Shelf，您也可按需选用 THLTVTopShelf 内置主题、实时时钟或上传图视频（点击即自动保存并生效）。")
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

    private var appIconCardView: some View {
        let activeIcon = currentIconOption
        return VStack(alignment: .leading, spacing: 22) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Apple TV 桌面图标")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundColor(TVColors.textPrimary)
                    Text("内置 \(appIconOptions.count) 套 3D 分层桌面图标，进入选择器后点选卡片即自动更换并保存。")
                        .font(.system(size: 16))
                        .foregroundColor(TVColors.textSecondary)
                }
                Spacer()
                Text(activeIcon.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(TVColors.primary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(TVColors.primary.opacity(0.14))
                    .cornerRadius(10)
            }

            HStack(spacing: 24) {
                currentIconPreviewView(for: activeIcon)
                    .frame(width: 220, height: 132)
                    .background(TVColors.subtleSurfaceHigh)
                    .cornerRadius(14)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(TVColors.borderSubtle, lineWidth: 1))

                VStack(alignment: .leading, spacing: 8) {
                    metricBadge(title: "当前图标", value: activeIcon.title)
                    Text(activeIcon.subtitle.isEmpty ? "支持随时恢复默认主图标" : activeIcon.subtitle)
                        .font(.system(size: 16))
                        .foregroundColor(TVColors.textSecondary)
                }
                Spacer()
            }

            TVButton(
                title: "选择桌面图标",
                icon: "app.badge.fill",
                isProminent: true,
                accessibilityID: "settings.desktop.openAppIconPicker"
            ) {
                showingAppIconPicker = true
            }
        }
        .padding(24)
        .background(TVColors.surfaceCard)
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(TVColors.borderSubtle, lineWidth: 1))
        .cornerRadius(20)
    }

    @ViewBuilder
    private func currentIconPreviewView(for option: THLTVAppIconOption) -> some View {
        if let localName = option.previewImageName, !localName.isEmpty {
            THLRedLookResourceBundle.swiftUIImage(named: localName)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .clipped()
        } else if let bundledName = option.bundledPreviewImageName,
                  !bundledName.isEmpty,
                  let img = THLTVTopShelfResourceBundle.shared.image(named: bundledName) {
            Image(uiImage: img)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .clipped()
        } else {
            THLRedLookResourceBundle.swiftUIImage(named: defaultPreviewAsset)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .clipped()
        }
    }

    private var topShelfCardView: some View {
        let modeText: String = {
            guard let sel = activeSelection else { return "使用 App 原版" }
            if sel.style == .appOriginal { return "使用 App 原版" }
            return sel.style.displayName
        }()
        let artworkText: String = {
            guard let sel = activeSelection, sel.style != .appOriginal else { return "原生静态大图" }
            let first = sel.selectedItems.first?.title ?? "糖葫芦精选"
            if sel.selectedItems.count > 1 {
                return "\(first) 等 \(sel.selectedItems.count) 项"
            }
            return first
        }()

        return VStack(alignment: .leading, spacing: 22) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Apple TV 桌面 Top Shelf")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundColor(TVColors.textPrimary)
                    Text("支持全屏轮播、宽屏横幅、多张小卡及实时桌面时钟，支持多选轮播与扫码传图传视频，点选即自动保存。")
                        .font(.system(size: 16))
                        .foregroundColor(TVColors.textSecondary)
                }
                Spacer()
                Text(modeText)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(TVColors.primary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(TVColors.primary.opacity(0.14))
                    .cornerRadius(10)
            }

            HStack(spacing: 32) {
                metricBadge(title: "当前模式", value: modeText)
                metricBadge(title: "当前封面", value: artworkText)
            }

            HStack(spacing: 18) {
                TVButton(
                    title: "自定义桌面 Top Shelf",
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
}
