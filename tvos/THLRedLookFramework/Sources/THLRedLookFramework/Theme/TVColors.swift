import SwiftUI
import UIKit

// MARK: - 统一全局色彩系统 (黑曜石红深色 / 月耀云银浅色双主题)
public enum TVColors {
    // MARK: - 动态色板构建辅助
    private static func uiColor(hex: UInt32, alpha: CGFloat = 1.0) -> UIColor {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        return UIColor(red: r, green: g, blue: b, alpha: alpha)
    }

    public static func dynamic(
        lightHex: UInt32,
        darkHex: UInt32,
        lightAlpha: CGFloat = 1.0,
        darkAlpha: CGFloat = 1.0
    ) -> Color {
        Color(uiColor: UIColor { traitCollection in
            traitCollection.userInterfaceStyle == .light
                ? uiColor(hex: lightHex, alpha: lightAlpha)
                : uiColor(hex: darkHex, alpha: darkAlpha)
        })
    }

    public static func resolvedHex(for color: Color, style: UIUserInterfaceStyle) -> UInt32 {
        let resolved = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
        let ri = UInt32(max(0, min(255, Int((r * 255.0).rounded()))))
        let gi = UInt32(max(0, min(255, Int((g * 255.0).rounded()))))
        let bi = UInt32(max(0, min(255, Int((b * 255.0).rounded()))))
        return (ri << 16) | (gi << 8) | bi
    }

    // MARK: - 基础纯色与系统色（恒定语义，不随明暗主题反转）
    public static let pureWhite = Color.white
    public static let pureBlack = Color.black
    public static let white = Color.white
    public static let black = Color.black
    public static let clear = Color.clear
    public static let red = Color(red: 245.0 / 255.0, green: 15.0 / 255.0, blue: 35.0 / 255.0)
    public static let blue = Color(red: 41.0 / 255.0, green: 121.0 / 255.0, blue: 255.0 / 255.0)
    public static let green = Color(red: 0.0, green: 200.0 / 255.0, blue: 83.0 / 255.0)
    public static let yellow = Color(red: 1.0, green: 192.0 / 255.0, blue: 40.0 / 255.0)
    public static let orange = Color(red: 1.0, green: 152.0 / 255.0, blue: 0.0)
    public static let purple = Color(red: 156.0 / 255.0, green: 39.0 / 255.0, blue: 176.0 / 255.0)
    public static let pink = Color(red: 233.0 / 255.0, green: 30.0 / 255.0, blue: 99.0 / 255.0)
    public static let gray = Color(red: 158.0 / 255.0, green: 158.0 / 255.0, blue: 158.0 / 255.0)
    public static let secondary = dynamic(lightHex: 0x474A54, darkHex: 0xA1A1AA)
    public static let uiWhite = UIColor.white
    public static let uiBlack = UIColor.black
    public static let uiClear = UIColor.clear

    // MARK: - 核心品牌与高亮强调色
    public static let primary = dynamic(lightHex: 0xE30B1E, darkHex: 0xF50F23)
    public static let accent = primary
    public static let primaryHover = dynamic(lightHex: 0xF50F23, darkHex: 0xFF3647)
    public static let activeRed = dynamic(lightHex: 0xE30B1E, darkHex: 0xF50F23)
    public static let activeRedHighlight = dynamic(lightHex: 0xF50F23, darkHex: 0xFF3647)
    public static let inactiveRed = dynamic(lightHex: 0xB80616, darkHex: 0xC9081A)
    public static let playIconRed = dynamic(lightHex: 0xE30B1E, darkHex: 0xFF3647)
    public static let historyAccentRed = dynamic(lightHex: 0xB80616, darkHex: 0xA30715)

    // MARK: - 全局背景与明暗渐变 (Dark: 黑曜石 / Light: 云银灰阶)
    public static let background = dynamic(lightHex: 0xDDE0E6, darkHex: 0x0B0B0D)
    public static let bgGradTopLeading = dynamic(lightHex: 0xE2E5EB, darkHex: 0x0B0B0D)
    public static let bgGradCenter = dynamic(lightHex: 0xDCDFE6, darkHex: 0x0E0E12)
    public static let bgGradBottomTrailing = dynamic(lightHex: 0xD2D6DF, darkHex: 0x111115)

    public static var backgroundGradient: LinearGradient {
        LinearGradient(
            colors: [bgGradTopLeading, bgGradCenter, bgGradBottomTrailing],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    // MARK: - 表面卡片与明暗层级 (Surfaces & Cards)
    public static let surfaceDark = dynamic(lightHex: 0xFFFFFF, darkHex: 0x131316)
    public static let surfaceCard = dynamic(lightHex: 0xFFFFFF, darkHex: 0x1B1B1F)
    public static let surfaceFocused = dynamic(lightHex: 0xE6E9F0, darkHex: 0x222227)
    public static let surfaceLight = dynamic(lightHex: 0xD5D9E2, darkHex: 0x2B2B31)
    public static let subtleSurface = dynamic(lightHex: 0x121215, darkHex: 0xFFFFFF, lightAlpha: 0.06, darkAlpha: 0.04)
    public static let subtleSurfaceHigh = dynamic(lightHex: 0xE4E7ED, darkHex: 0x222227)
    public static let buttonNeutral = dynamic(lightHex: 0xE8EBF0, darkHex: 0x1B1B1F)
    public static let buttonFocusedGradStart = dynamic(lightHex: 0xDCE0E8, darkHex: 0x2B2B31)
    public static let buttonFocusedGradEnd = dynamic(lightHex: 0xCFD4DE, darkHex: 0x222227)
    public static let drawerBackground = dynamic(lightHex: 0xFFFFFF, darkHex: 0x131316, lightAlpha: 0.96, darkAlpha: 0.96)

    // 重点操作按钮渐变 (赤红金属光泽)
    public static let prominentGradStart = dynamic(lightHex: 0xF50F23, darkHex: 0xF50F23)
    public static let prominentGradEnd = dynamic(lightHex: 0xC9081A, darkHex: 0xC9081A)
    public static var prominentGradient: LinearGradient {
        LinearGradient(
            colors: [prominentGradStart, prominentGradEnd],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    // 胶囊选中高亮渐变
    public static var capsuleSelectedGradient: LinearGradient {
        LinearGradient(
            colors: [activeRed, inactiveRed],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
    public static var capsuleDefaultGradient: LinearGradient {
        LinearGradient(
            colors: [primary, inactiveRed],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    // 剧集播放态渐变
    public static var episodeActiveGradient: LinearGradient {
        LinearGradient(
            colors: [activeRed, activeRedHighlight],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
    public static var episodeInactiveGradient: LinearGradient {
        LinearGradient(
            colors: [primary.opacity(0.28), historyAccentRed.opacity(0.32)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    // MARK: - 焦点边框与阴影 (Focus & Shadows)
    public static let focusedBorderColor = dynamic(lightHex: 0xE30B1E, darkHex: 0xF50F23)
    public static let focusedShadowColor = dynamic(lightHex: 0x0F172A, darkHex: 0xF50F23, lightAlpha: 0.22, darkAlpha: 0.42)
    public static let focusedShadowStrong = dynamic(lightHex: 0xE30B1E, darkHex: 0xF50F23, lightAlpha: 0.34, darkAlpha: 0.58)
    public static let cardShadow = dynamic(lightHex: 0x0F172A, darkHex: 0x000000, lightAlpha: 0.14, darkAlpha: 0.45)
    public static let drawerShadow = dynamic(lightHex: 0x0F172A, darkHex: 0x000000, lightAlpha: 0.24, darkAlpha: 0.85)
    public static let borderSubtle = dynamic(lightHex: 0xCED2DC, darkHex: 0xFFFFFF, lightAlpha: 1.0, darkAlpha: 0.08)
    public static let borderMedium = dynamic(lightHex: 0xB4BAC6, darkHex: 0x2E2E34)
    public static let borderSelected = dynamic(lightHex: 0x9BA3B4, darkHex: 0xFFFFFF, lightAlpha: 1.0, darkAlpha: 0.25)

    // MARK: - 文本排版与辅助指示色
    public static let textPrimary = dynamic(lightHex: 0x121215, darkHex: 0xF5F5F7)
    public static let textSecondary = dynamic(lightHex: 0x474A54, darkHex: 0xA1A1AA)
    public static let textMuted = dynamic(lightHex: 0x6E7380, darkHex: 0x6B6B73)
    public static let vipAccent = dynamic(lightHex: 0xD99B00, darkHex: 0xFFC028)
    public static let vipTextFocused = Color(red: 0.45, green: 0.28, blue: 0.0)
    public static let successGreen = dynamic(lightHex: 0x16A34A, darkHex: 0x00C853)
    public static let tagBackground = dynamic(lightHex: 0xD5D9E2, darkHex: 0x000000, lightAlpha: 1.0, darkAlpha: 0.4)
    public static let focusedTagBackground = dynamic(lightHex: 0xC8CDD8, darkHex: 0x000000, lightAlpha: 1.0, darkAlpha: 0.18)

    // MARK: - 更新内容与版本面板指示色
    public static let releaseLatestBadge = dynamic(lightHex: 0xE30B1E, darkHex: 0xF50F23)
    public static let releaseDateText = textSecondary
    public static let releaseTimelineDot = dynamic(lightHex: 0xE30B1E, darkHex: 0xF50F23, lightAlpha: 0.9, darkAlpha: 0.85)
    public static let releaseTimelineLine = borderMedium
    public static let releaseBulletPoint = textPrimary

    // MARK: - 设置与侧边栏专用业务色 (纯净中性表面)
    public static let categorySelectedBg = dynamic(lightHex: 0xE5E8EF, darkHex: 0x222227)
    public static let settingsSidebarBg = dynamic(lightHex: 0xFFFFFF, darkHex: 0x131316)
    public static let storageFocusedBg = dynamic(lightHex: 0xFFFFFF, darkHex: 0x222227)
    public static let storageDefaultBg = dynamic(lightHex: 0xFFFFFF, darkHex: 0x1B1B1F)
    public static let contactFocusedBg = dynamic(lightHex: 0xFFFFFF, darkHex: 0x222227)
    public static let contactDefaultBg = dynamic(lightHex: 0xFFFFFF, darkHex: 0x1B1B1F)
    public static let contactCardFocusedBg = dynamic(lightHex: 0xFFFFFF, darkHex: 0x222227)
    public static let contactCardDefaultBg = dynamic(lightHex: 0xFFFFFF, darkHex: 0x1B1B1F)
    public static let aboutGradStart = dynamic(lightHex: 0xFFFFFF, darkHex: 0x222227)
    public static let aboutGradEnd = dynamic(lightHex: 0xE5E8EF, darkHex: 0x1B1B1F)
    public static let aboutCardFocused = dynamic(lightHex: 0xFFFFFF, darkHex: 0x222227)
    public static let aboutCardDefault = dynamic(lightHex: 0xFFFFFF, darkHex: 0x1B1B1F)
    public static let helpFocusedBg = dynamic(lightHex: 0xFFFFFF, darkHex: 0x222227)
    public static let helpDefaultBg = dynamic(lightHex: 0xFFFFFF, darkHex: 0x1B1B1F)
    public static let sourcePanelItemBg = dynamic(lightHex: 0xFFFFFF, darkHex: 0x1B1B1F)
    public static let sourceCardFocused = dynamic(lightHex: 0xFFFFFF, darkHex: 0x222227)
    public static let sourceCardActive = dynamic(lightHex: 0xFFFFFF, darkHex: 0x222227)
    public static let sourceCardSelected = dynamic(lightHex: 0xE5E8EF, darkHex: 0x222227)
    public static let sourceCardDefault = dynamic(lightHex: 0xFFFFFF, darkHex: 0x1B1B1F)
    public static let sourceCardInactive = dynamic(lightHex: 0xFFFFFF, darkHex: 0x1B1B1F)
    public static let sourceCardIconBg = dynamic(lightHex: 0xE4E7ED, darkHex: 0x2B2B31)
    public static let sourceDeleteBg = dynamic(lightHex: 0xE30B1E, darkHex: 0xF50F23, lightAlpha: 0.10, darkAlpha: 0.12)
    public static let sourceDeleteBorder = dynamic(lightHex: 0xE30B1E, darkHex: 0xF50F23, lightAlpha: 0.35, darkAlpha: 0.35)
    public static let sourceDeleteFocusedBg = dynamic(lightHex: 0xE30B1E, darkHex: 0xF50F23, lightAlpha: 0.92, darkAlpha: 0.88)
    public static let darkPlaceholderBg = dynamic(lightHex: 0xD5D9E2, darkHex: 0x1B1B1F)
    public static let textPrimaryLight = Color(red: 18.0 / 255.0, green: 18.0 / 255.0, blue: 21.0 / 255.0)
    public static let splitViewSidebarBg = dynamic(lightHex: 0xFFFFFF, darkHex: 0x131316)

    // MARK: - 诊断面板与状态指示色
    public static let diagnosticFailedBg = dynamic(lightHex: 0xFEE2E2, darkHex: 0x3B1519)
    public static let diagnosticSuccessBg = dynamic(lightHex: 0xDCFCE7, darkHex: 0x152E22)
    public static let diagnosticFailedText = dynamic(lightHex: 0xDC2626, darkHex: 0xFF4D58)
    public static let diagnosticSuccessText = dynamic(lightHex: 0x16A34A, darkHex: 0x4ADE80)

    // MARK: - 剧集详情与播放页微渐变底色
    public static let detailTopGradient = dynamic(lightHex: 0xD5D9E2, darkHex: 0x1B1B1F)
    public static let detailCardBg = dynamic(lightHex: 0xFFFFFF, darkHex: 0x1B1B1F)
    public static let playerTopGradient = Color(red: 13.0 / 255.0, green: 18.0 / 255.0, blue: 28.0 / 255.0)
    public static let playerOverlayBg = Color(red: 11.0 / 255.0, green: 11.0 / 255.0, blue: 13.0 / 255.0)
    public static let cardOverlayBg = dynamic(lightHex: 0xFFFFFF, darkHex: 0x222227)
    public static let downloadsCardBg = dynamic(lightHex: 0xFFFFFF, darkHex: 0x1B1B1F)

    // MARK: - 封面海报缺省 6 套艺术渐变 (按 id 散列选取)
    public static let coverGradients: [[Color]] = [
        [Color(red: 0.54, green: 0.07, blue: 0.13), Color(red: 0.09, green: 0.09, blue: 0.11)], // 绯红暗夜
        [Color(red: 0.11, green: 0.23, blue: 0.44), Color(red: 0.06, green: 0.08, blue: 0.11)], // 极光深蓝
        [Color(red: 0.26, green: 0.17, blue: 0.48), Color(red: 0.07, green: 0.07, blue: 0.10)], // 霓虹紫魅
        [Color(red: 0.56, green: 0.36, blue: 0.08), Color(red: 0.09, green: 0.08, blue: 0.07)], // 耀金流光
        [Color(red: 0.05, green: 0.43, blue: 0.40), Color(red: 0.06, green: 0.09, blue: 0.09)], // 翡翠墨绿
        [Color(red: 0.26, green: 0.32, blue: 0.39), Color(red: 0.07, green: 0.09, blue: 0.10)]
    ]

    public static let glassAmbientBaseTop = dynamic(lightHex: 0xE6EAF2, darkHex: 0x0B0C10)
    public static let glassAmbientBaseBottom = dynamic(lightHex: 0xDCE1EC, darkHex: 0x0E1016)
    public static let glassAmbientPrimary = dynamic(lightHex: 0xF50F23, darkHex: 0xF50F23, lightAlpha: 0.05, darkAlpha: 0.09)
    public static let glassAmbientSecondary = dynamic(lightHex: 0x64748B, darkHex: 0x3B82F6, lightAlpha: 0.06, darkAlpha: 0.08)
    public static let glassAmbientHighlight = dynamic(lightHex: 0xFFFFFF, darkHex: 0xFFFFFF, lightAlpha: 0.25, darkAlpha: 0.03)

    public static let glassSurfaceTop = dynamic(lightHex: 0xFFFFFF, darkHex: 0x20222A, lightAlpha: 0.72, darkAlpha: 0.56)
    public static let glassSurfaceBottom = dynamic(lightHex: 0xF5F7FB, darkHex: 0x16171E, lightAlpha: 0.58, darkAlpha: 0.44)
    public static let glassElevatedTop = dynamic(lightHex: 0xFFFFFF, darkHex: 0x252731, lightAlpha: 0.84, darkAlpha: 0.70)
    public static let glassElevatedBottom = dynamic(lightHex: 0xF4F6FB, darkHex: 0x171820, lightAlpha: 0.74, darkAlpha: 0.58)
    public static let glassCapsuleTop = dynamic(lightHex: 0xFFFFFF, darkHex: 0x282B36, lightAlpha: 0.78, darkAlpha: 0.62)
    public static let glassCapsuleBottom = dynamic(lightHex: 0xF2F5FA, darkHex: 0x181A22, lightAlpha: 0.66, darkAlpha: 0.48)
    public static let glassOverlayTop = Color(red: 22.0 / 255.0, green: 24.0 / 255.0, blue: 31.0 / 255.0, opacity: 0.76)
    public static let glassOverlayBottom = Color(red: 13.0 / 255.0, green: 14.0 / 255.0, blue: 19.0 / 255.0, opacity: 0.64)
    public static let glassAccentTop = dynamic(lightHex: 0xF50F23, darkHex: 0xFF3647, lightAlpha: 0.12, darkAlpha: 0.20)
    public static let glassAccentBottom = dynamic(lightHex: 0xE30B1E, darkHex: 0xF50F23, lightAlpha: 0.06, darkAlpha: 0.10)
    public static let glassProminentTop = dynamic(lightHex: 0xF5192D, darkHex: 0xF92638, lightAlpha: 0.94, darkAlpha: 0.92)
    public static let glassProminentBottom = dynamic(lightHex: 0xD20819, darkHex: 0xCC0818, lightAlpha: 0.90, darkAlpha: 0.88)
    public static let glassFocusedTop = dynamic(lightHex: 0xFFFFFF, darkHex: 0x353947, lightAlpha: 0.96, darkAlpha: 0.84)
    public static let glassFocusedBottom = dynamic(lightHex: 0xF1F4FA, darkHex: 0x252833, lightAlpha: 0.90, darkAlpha: 0.74)

    public static let glassRimTop = dynamic(lightHex: 0xFFFFFF, darkHex: 0xFFFFFF, lightAlpha: 0.72, darkAlpha: 0.18)
    public static let glassRimMid = dynamic(lightHex: 0xFFFFFF, darkHex: 0xFFFFFF, lightAlpha: 0.28, darkAlpha: 0.07)
    public static let glassRimBottom = dynamic(lightHex: 0x10131C, darkHex: 0xFFFFFF, lightAlpha: 0.09, darkAlpha: 0.09)
    public static let glassRimOverlayTop = Color.white.opacity(0.20)
    public static let glassRimOverlayMid = Color.white.opacity(0.07)
    public static let glassRimOverlayBottom = Color.white.opacity(0.10)
    public static let glassRimAccentTop = dynamic(lightHex: 0xF50F23, darkHex: 0xFF5C6A, lightAlpha: 0.42, darkAlpha: 0.48)
    public static let glassRimAccentBottom = dynamic(lightHex: 0xE30B1E, darkHex: 0xF50F23, lightAlpha: 0.16, darkAlpha: 0.20)

    public static let glassGloss = dynamic(lightHex: 0xFFFFFF, darkHex: 0xFFFFFF, lightAlpha: 0.22, darkAlpha: 0.06)
    public static let glassGlossOverlay = Color.white.opacity(0.07)
    public static let glassShadow = dynamic(lightHex: 0x1E293B, darkHex: 0x000000, lightAlpha: 0.08, darkAlpha: 0.28)
    public static let glassGlowAccent = dynamic(lightHex: 0xE30B1E, darkHex: 0xF50F23, lightAlpha: 0.16, darkAlpha: 0.24)
    public static let glassGlowFocused = dynamic(lightHex: 0xE30B1E, darkHex: 0xF50F23, lightAlpha: 0.28, darkAlpha: 0.45)
    public static let sidebarScrimLeading = dynamic(lightHex: 0x1E222B, darkHex: 0x050608, lightAlpha: 0.26, darkAlpha: 0.64)
    public static let sidebarScrimMid = dynamic(lightHex: 0x1E222B, darkHex: 0x050608, lightAlpha: 0.10, darkAlpha: 0.34)
    public static let sidebarScrimTrailing = dynamic(lightHex: 0x1E222B, darkHex: 0x050608, lightAlpha: 0.0, darkAlpha: 0.0)
}

// MARK: - 全局色彩预览
#Preview("TV Colors Palette") {
    let tiles: [(String, Color)] = [
        ("primary", TVColors.primary),
        ("primaryHover", TVColors.primaryHover),
        ("activeRed", TVColors.activeRed),
        ("background", TVColors.background),
        ("surfaceDark", TVColors.surfaceDark),
        ("surfaceCard", TVColors.surfaceCard),
        ("surfaceFocused", TVColors.surfaceFocused),
        ("vipAccent", TVColors.vipAccent)
    ]
    ScrollView {
        VStack(alignment: .leading, spacing: 20) {
            Text("TVColors Palette").font(.title.bold()).foregroundColor(TVColors.textPrimary)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150))], spacing: 16) {
                ForEach(tiles, id: \.0) { name, color in
                    VStack {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(color)
                            .frame(height: 80)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(TVColors.borderMedium, lineWidth: 1))
                        Text(name)
                            .font(.caption)
                            .foregroundColor(TVColors.textPrimary)
                    }
                }
            }
        }
        .padding(40)
    }
    .background(TVColors.backgroundGradient)
}
