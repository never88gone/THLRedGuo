import 'package:flutter/material.dart';

/// 全局统一色彩中心（糖葫芦Haw 品牌视觉设计规范）
/// 规则：除本文件外，整个工程禁止出现任何硬编码 Color 构造或 Colors 静态引用。
abstract final class AppColors {
  // ==========================================
  // 1. 品牌核心色彩 (Brand Accent)
  // ==========================================
  /// 品牌主色（纯正赤红）
  static const Color hongguoRed = Color(0xFFF50F23);

  /// 品牌高亮/悬停浅红
  static const Color hongguoRedLight = Color(0xFFFF3647);

  /// 品牌深色/按下态深红
  static const Color hongguoRedDark = Color(0xFFE30B1E);

  /// 品牌辅助暗赤红（渐变收口高光）
  static const Color hongguoOrange = Color(0xFFC9081A);

  /// 暖金皇冠/精选角标
  static const Color hongguoGold = Color(0xFFFFC028);

  /// 琥珀金高光
  static const Color hongguoAmber = Color(0xFFFF9800);

  /// 极光蓝辅助色
  static const Color hongguoCyan = Color(0xFF00E5FF);

  // ==========================================
  // 2. 基础系统颜色 (Base Colors)
  // ==========================================
  static const Color transparent = Color(0x00000000);
  static const Color white = Color(0xFFFFFFFF);
  static const Color black = Color(0xFF000000);
  static const Color success = Color(0xFF00C853);
  static const Color warning = Color(0xFFFFAB00);
  static const Color error = Color(0xFFFF2438);
  static const Color info = Color(0xFF2979FF);
  static const Color grey = Color(0xFF9E9E9E);
  static const Color greyLight = Color(0xFFEAEAEF);
  static const Color greyDark = Color(0xFF52525B);
  static const Color blue = Color(0xFF2196F3);
  static const Color green = Color(0xFF4CAF50);
  static const Color red = Color(0xFFF44336);
  static const Color orange = Color(0xFFFF9800);
  static const Color amber = Color(0xFFFFC107);
  static const Color purple = Color(0xFF9C27B0);
  static const Color brown = Color(0xFF795548);

  // ==========================================
  // 3. 深色主题环境色彩 (Dark Mode Surfaces)
  // ==========================================
  /// 深色纯正中性黑曜石背景
  static const Color darkBackground = Color(0xFF0B0B0D);

  /// 深色主面板/导航底色（中性炭黑）
  static const Color darkSurface = Color(0xFF131316);

  /// 深色卡片/条目表面（中性石墨灰）
  static const Color darkCard = Color(0xFF1B1B1F);

  /// 深色悬浮/弹窗表面
  static const Color darkSurfaceHigh = Color(0xFF222227);

  /// 深色抬升表面
  static const Color darkSurfaceElevated = Color(0xFF222227);

  /// 深色高亮微卡片
  static const Color darkSurfaceHighest = Color(0xFF2B2B31);

  /// 深色描边与分隔线
  static const Color darkBorder = Color(0xFF2E2E34);

  /// 深色弱化边框
  static const Color darkBorderSubtle = Color(0xFF222226);

  // ==========================================
  // 4. 浅色主题环境色彩 (Light Mode Surfaces)
  // ==========================================
  /// 浅色纯净月耀云银背景
  static const Color lightBackground = Color(0xFFF4F4F5);

  /// 浅色白底表面
  static const Color lightSurface = Color(0xFFFFFFFF);

  /// 浅色卡片
  static const Color lightCard = Color(0xFFFFFFFF);

  /// 浅色次级面板
  static const Color lightSurfaceHigh = Color(0xFFEAEAEF);

  /// 浅色高亮小部件
  static const Color lightSurfaceHighest = Color(0xFFE0E0E6);

  /// 浅色细边框
  static const Color lightBorder = Color(0xFFD4D4DB);

  /// 浅色弱化线条
  static const Color lightBorderSubtle = Color(0xFFE4E4EA);

  // ==========================================
  // 5. 文字排版色彩 (Typography)
  // ==========================================
  /// 深色主标题
  static const Color textPrimaryDark = Color(0xFFF5F5F7);

  /// 深色次级说明
  static const Color textSecondaryDark = Color(0xFFA1A1AA);

  /// 深色占位符/弱化文本
  static const Color textTertiaryDark = Color(0xFF6B6B73);

  /// 默认主文本（深色环境纯白）
  static const Color textPrimary = textPrimaryDark;

  /// 默认次级文本
  static const Color textSecondary = textSecondaryDark;

  /// 默认弱化文本
  static const Color textTertiary = textTertiaryDark;

  /// 浅色主标题
  static const Color textPrimaryLight = Color(0xFF121215);

  /// 浅色次级说明
  static const Color textSecondaryLight = Color(0xFF52525B);

  /// 浅色弱化文本
  static const Color textTertiaryLight = Color(0xFF8B8B96);

  // ==========================================
  // 6. 视频播放器与全屏剧场专属色彩 (Player Scene)
  // ==========================================
  /// 播放器环境黑场
  static const Color playerSceneDark = Color(0xFF07090E);

  /// 播放器容器底色
  static const Color playerSurface = Color(0xFF0D121C);

  /// 顶部微暗遮罩渐变起止
  static const Color playerMaskTop = Color(0xAA000000);

  /// 底部深黑遮罩渐变起止
  static const Color playerMaskBottom = Color(0xE6000000);

  /// 半透明控制层毛玻璃底色
  static const Color playerControlsOverlay = Color(0x5C000000);

  /// 顶部/底部半透明胶囊按钮底色
  static const Color playerPillButton = Color(0x4D000000);

  /// 播放器覆盖按钮背景色
  static const Color playerOverlayButton = playerPillButton;

  /// 播放器进度条底槽颜色
  static const Color playerProgressInactive = Color(0x3DFFFFFF);

  /// 播放器缓存进度颜色
  static const Color playerProgressBuffered = Color(0x66FFFFFF);

  /// 播放器激活高亮颜色（品牌赤红）
  static const Color playerProgressActive = Color(0xFFF50F23);

  /// 弹幕开关激活背景
  static const Color danmakuActiveBg = Color(0xFFF50F23);

  /// 播放器手势 HUD 卡片半透明背景
  static const Color playerGestureHudBackground = Color(0xCC000000);

  /// 播放器手势 HUD 卡片边框微光
  static const Color playerGestureHudBorder = Color(0x1FFFFFFF);

  /// 播放器手势 HUD 阴影色彩
  static const Color playerGestureHudShadow = Color(0x73000000);

  /// 播放器手势 HUD 进度条底槽颜色
  static const Color playerGestureHudTrack = Color(0x3DFFFFFF);

  /// 播放器手势 HUD 进度高亮色（琥珀金/活力橙）
  static const Color playerGestureHudHighlight = Color(0xFFFF9800);

  /// 播放器手势 HUD 次级说明文本
  static const Color playerGestureHudTextSecondary = Color(0xB3FFFFFF);

  /// 播放器中央主播放按钮毛玻璃深色背景
  static const Color playerCenterMainBg = Color(0x73000000);

  /// 播放器中央主播放按钮悬停/高光背景 (融入微弱暖红微光)
  static const Color playerCenterMainBgHover = Color(0x8A1A0B0E);

  /// 播放器中央主播放按钮高光微白边框
  static const Color playerCenterMainBorder = Color(0x40FFFFFF);

  /// 播放器中央主播放按钮悬停边框
  static const Color playerCenterMainBorderHover = Color(0x8CFFFFFF);

  /// 播放器中央切集按钮毛玻璃背景
  static const Color playerCenterSkipBg = Color(0x4D000000);

  /// 播放器中央切集按钮悬停背景
  static const Color playerCenterSkipBgHover = Color(0x6E000000);

  /// 播放器中央切集按钮边框
  static const Color playerCenterSkipBorder = Color(0x26FFFFFF);

  /// 播放器中央切集按钮悬停边框
  static const Color playerCenterSkipBorderHover = Color(0x66FFFFFF);

  // ==========================================
  // 7. 电影大片视觉微光与粒子 (Cinematic Glow & Sparks)
  // ==========================================
  static const Color cinemaGlowCenter = Color(0xFFFFE082);
  static const Color cinemaGlowMid = Color(0xFFFF7043);
  static const Color cinemaGlowOuter = Color(0xFFF50F23);
  static const Color cinemaSteelBlue = Color(0xFF64B5F6);
  static const Color cinemaSilhouette = Color(0xFF0A0E18);
  static const Color cinemaSparkGold = Color(0xFFFFD54F);
  static const Color cinemaSparkOrange = Color(0xFFFF8A65);

  // ==========================================
  // 8. 九宫格手势锁专属色彩 (Pattern Lock Scene)
  // ==========================================
  static const Color patternDotNormal = Color(0xFFB0B3BD);
  static const Color patternDotNormalDark = Color(0xFF4A4E5D);
  static const Color patternDotRing = Color(0x339E9E9E);
  static const Color patternDotActive = Color(0xFFF50F23);
  static const Color patternHaloActive = Color(0x33F50F23);
  static const Color patternLineActive = Color(0xFFF50F23);
  static const Color patternDotError = Color(0xFFFF2438);
  static const Color patternHaloError = Color(0x33FF2438);
  static const Color patternLineError = Color(0xFFFF2438);

  // ==========================================
  // 9. 界面高频半透明场景常量（杜绝业务层动态计算）
  // ==========================================
  /// 选中的微高亮卡片背景 (品牌红 12% 透明)
  static const Color accentSubtle12 = Color(0x1FF50F23);

  /// 微弱品牌红背景 (品牌红 8% 透明)
  static const Color accentSubtle08 = Color(0x14F50F23);

  /// 边框微弱品牌红 (品牌红 40% 透明)
  static const Color accentBorder40 = Color(0x66F50F23);

  /// 滑块激活轨道弱红 (品牌红 35% 透明)
  static const Color accentTrack35 = Color(0x59F50F23);

  /// 成功态轻量浅绿背景 (成功绿 15% 透明)
  static const Color successSubtle15 = Color(0x2600C853);

  /// 深色微卡片半透底 (深色最高表面 70% 透明)
  static const Color darkSurfaceHighest70 = Color(0xB32B2B31);

  /// 轻量遮罩纯黑半透底 (纯黑 20% 透明)
  static const Color blackSubtle20 = Color(0x33000000);

  // ==========================================
  // 10. 标准半透明白色阶梯 (White with Opacity)
  // ==========================================
  static const Color white06 = Color(0x0FFFFFFF);
  static const Color white08 = Color(0x14FFFFFF);
  static const Color white10 = Color(0x1AFFFFFF);
  static const Color white12 = Color(0x1FFFFFFF);
  static const Color white15 = Color(0x26FFFFFF);
  static const Color white20 = Color(0x33FFFFFF);
  static const Color white24 = Color(0x3DFFFFFF);
  static const Color white30 = Color(0x4DFFFFFF);
  static const Color white38 = Color(0x62FFFFFF);
  static const Color white40 = Color(0x66FFFFFF);
  static const Color white50 = Color(0x80FFFFFF);
  static const Color white54 = Color(0x8AFFFFFF);
  static const Color white60 = Color(0x99FFFFFF);
  static const Color white70 = Color(0xB3FFFFFF);
  static const Color white80 = Color(0xCCFFFFFF);

  // ==========================================
  // 11. 标准半透明黑色阶梯 (Black with Opacity)
  // ==========================================
  static const Color black10 = Color(0x1A000000);
  static const Color black12 = Color(0x1F000000);
  static const Color black20 = Color(0x33000000);
  static const Color black24 = Color(0x3D000000);
  static const Color black25 = Color(0x40000000);
  static const Color black30 = Color(0x4D000000);
  static const Color black33 = Color(0x55000000);
  static const Color black35 = Color(0x59000000);
  static const Color black38 = Color(0x61000000);
  static const Color black40 = Color(0x66000000);
  static const Color black45 = Color(0x73000000);
  static const Color black46 = Color(0x77000000);
  static const Color black54 = Color(0x8A000000);
  static const Color black60 = Color(0x99000000);
  static const Color black80 = Color(0xCC000000);
  static const Color black85 = Color(0xD9000000);

  // ==========================================
  // 12. 业务特定场景颜色
  // ==========================================
  static const Color goldTagBg = Color(0x66FFC028);
  static const Color diagnosticErrorDark = Color(0xFF281414);
  static const Color diagnosticErrorDeeper = Color(0xFF1E0E0E);
  static const Color redShade50 = Color(0xFFFFEBEE);
  static const Color orangeShade200 = Color(0xFFFFCC80);
  static const Color brownShade800 = Color(0xFF4E342E);
  static const Color offlinePlayerPanel = Color(0xFF1B1B1F);
  static const Color feedOverlayDark = Color(0xD91A1A1E);
  static const Color rankingGold1 = Color(0xFFF50F23);
  static const Color rankingGold2 = Color(0xFFC9081A);
  static const Color rankingSilver1 = Color(0xFFFF8C00);
  static const Color rankingSilver2 = Color(0xFFFFA500);
  static const Color rankingBronze1 = Color(0xFF00B4DB);
  static const Color rankingBronze2 = Color(0xFF0083B0);
  static const Color darkAtmosphereTop = Color(0xFF161619);
  static const Color darkAtmosphereMid = Color(0xFF101013);
  static const Color surfaceCardGradStart = Color(0xFF1C1C21);
  static const Color surfaceCardGradEnd = Color(0xFF151518);
  static const Color surfaceActiveGradStart = Color(0xFF261417);
  static const Color surfaceActiveGradEnd = Color(0xFF191215);
  static const Color glassBorderStart = Color(0x38FFFFFF);
  static const Color glassBorderEnd = Color(0x0AFFFFFF);
  static const Color posterOverlayMid20 = Color(0x20000000);
  static const Color posterOverlayMid80 = Color(0x80000000);
  static const Color playerTopMaskStart = Color(0xCC000000);
  static const Color playerTopMaskMid = Color(0x66000000);
  static const Color playerBottomMaskStart = Color(0xF0000000);
  static const Color playerBottomMaskMid = Color(0x99000000);
  static const Color bottomNavGlassStart = Color(0xF5131316);
  static const Color bottomNavGlassEnd = Color(0xFC0B0B0D);
  static const Color playerFillDark1 = Color(0xFF1F1F24);
  static const Color playerFillDark2 = Color(0xFF141418);
  static const Color playerFillDark3 = Color(0xFF0A0A0C);
  static const Color playerFillPoster1 = Color(0xFF690A14);
  static const Color playerFillPoster2 = Color(0xFF3E080E);
  static const Color playerFillPoster3 = Color(0xFF140507);
  static const Color shadowPrimaryGlow = Color(0x59F50F23);
  static const Color shadowSoftCard = Color(0x52000000);
  static const Color shadowPillGlow = Color(0x3DF50F23);
  static const Color toastBackgroundDark = Color(0xFF241216);
  static const Color toastBorderDark = Color(0x7AF50F23);
  static const Color toastBackgroundLight = Color(0xFFFFF5F6);
  static const Color toastBorderLight = Color(0x66E30B1E);
  static const Color toastBadgeBgDark = Color(0x2BF50F23);
  static const Color toastBadgeBgLight = Color(0x1AE30B1E);
  static const Color toastErrorBackground = Color(0xFFC9081A);

  // ==========================================
  // 13. 辅助透明度工厂函数（杜绝业务层硬编码）
  // ==========================================
  /// 生成纯白半透明色
  static Color whiteWithAlpha(double alpha) =>
      Color.fromRGBO(255, 255, 255, alpha.clamp(0.0, 1.0));

  /// 生成纯黑半透明色
  static Color blackWithAlpha(double alpha) =>
      Color.fromRGBO(0, 0, 0, alpha.clamp(0.0, 1.0));

  /// 生成品牌红半透明色
  static Color hongguoRedWithAlpha(double alpha) =>
      Color.fromRGBO(245, 15, 35, alpha.clamp(0.0, 1.0));

  /// 生成成功绿半透明色
  static Color successWithAlpha(double alpha) =>
      Color.fromRGBO(0, 200, 83, alpha.clamp(0.0, 1.0));

  // ==========================================
  // 14. 液态玻璃 (Liquid Glass) 光学设计令牌
  // ==========================================
  /// 深色环境光斑底色（极淡暖绯红 + 冷曜蓝灰，让玻璃透射产生真实层次）
  static const Color glassAmbientBaseDark = Color(0xFF0A0B0F);
  static const Color glassAmbientWarmDark = Color(0x2EF50F23);
  static const Color glassAmbientCoolDark = Color(0x243B82F6);
  static const Color glassAmbientSoftDark = Color(0x14FFFFFF);

  /// 浅色环境光斑底色（云母银白 + 柔粉微晕 + 冰川蓝微晕）
  static const Color glassAmbientBaseLight = Color(0xFFF0F2F7);
  static const Color glassAmbientWarmLight = Color(0x1CF50F23);
  static const Color glassAmbientCoolLight = Color(0x1F60A5FA);
  static const Color glassAmbientSoftLight = Color(0x80FFFFFF);

  /// 深色常规玻璃填充渐变
  static const Color glassSurfaceDarkTop = Color(0x7824262E);
  static const Color glassSurfaceDarkBottom = Color(0x4A14151B);

  /// 深色浮层/导航栏/弹窗高透玻璃填充渐变
  static const Color glassElevatedDarkTop = Color(0x9E282A34);
  static const Color glassElevatedDarkBottom = Color(0x7A16171E);

  /// 深色胶囊玻璃填充渐变
  static const Color glassCapsuleDarkTop = Color(0x8A2C2F3A);
  static const Color glassCapsuleDarkBottom = Color(0x5A191A22);

  /// 浅色常规玻璃填充渐变
  static const Color glassSurfaceLightTop = Color(0xC7FFFFFF);
  static const Color glassSurfaceLightBottom = Color(0x94FFFFFF);

  /// 浅色浮层/导航栏/弹窗高透玻璃填充渐变
  static const Color glassElevatedLightTop = Color(0xE0FFFFFF);
  static const Color glassElevatedLightBottom = Color(0xB8F6F8FC);

  /// 浅色胶囊玻璃填充渐变
  static const Color glassCapsuleLightTop = Color(0xD6FFFFFF);
  static const Color glassCapsuleLightBottom = Color(0xA6F3F5FA);

  /// 播放器/深色媒体浮层专属玻璃填充渐变
  static const Color glassOverlayTop = Color(0x6B1C1E26);
  static const Color glassOverlayBottom = Color(0x420D0E14);

  /// 品牌红强调液态玻璃填充渐变
  static const Color glassAccentTop = Color(0x42FF3647);
  static const Color glassAccentBottom = Color(0x1FF50F23);
  static const Color glassAccentLightTop = Color(0x2BF50F23);
  static const Color glassAccentLightBottom = Color(0x14E30B1E);

  /// 折射高光描边色阶（Specular Rim）
  static const Color glassRimDarkTop = Color(0x5CFFFFFF);
  static const Color glassRimDarkMid = Color(0x1AFFFFFF);
  static const Color glassRimDarkBottom = Color(0x2EFFFFFF);

  static const Color glassRimLightTop = Color(0xF2FFFFFF);
  static const Color glassRimLightMid = Color(0x80FFFFFF);
  static const Color glassRimLightBottom = Color(0x1F10131C);

  static const Color glassRimOverlayTop = Color(0x52FFFFFF);
  static const Color glassRimOverlayMid = Color(0x17FFFFFF);
  static const Color glassRimOverlayBottom = Color(0x29FFFFFF);

  static const Color glassRimAccentTop = Color(0x99FF5C6A);
  static const Color glassRimAccentBottom = Color(0x33F50F23);

  /// 顶部内折射镜面高光带
  static const Color glassGlossDark = Color(0x29FFFFFF);
  static const Color glassGlossLight = Color(0x9EFFFFFF);
  static const Color glassGlossOverlay = Color(0x24FFFFFF);

  /// 玻璃柔和投影
  static const Color glassShadowDark = Color(0x66000000);
  static const Color glassShadowLight = Color(0x1A1E293B);
  static const Color glassInnerGlowLight = Color(0x66FFFFFF);
  static const Color glassInnerGlowDark = Color(0x12FFFFFF);

  /// Toast 玻璃底色
  static const Color toastGlassDarkTop = Color(0xB826161B);
  static const Color toastGlassDarkBottom = Color(0x9916141A);
  static const Color toastGlassLightTop = Color(0xE0FFF6F7);
  static const Color toastGlassLightBottom = Color(0xC7FFFFFF);
}
