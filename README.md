<div align="center">
  <img src="assets/branding/app_icon.png" width="96" height="96" alt="糖葫芦Haw Logo" />

  <h1>糖葫芦Haw (THLRedLook)</h1>

  <p><strong>把短剧搬上手机、电脑、客厅电视和 CarPlay 车载屏。<br />数据与播放全程留在本机，打开就能看。</strong></p>

  <p>
    <a href="https://github.com/never88gone/THLRedGuo/stargazers"><img src="https://img.shields.io/github/stars/never88gone/THLRedGuo?style=flat-square&logo=github&color=e02424" alt="GitHub Stars" /></a>
    <a href="https://github.com/never88gone/THLRedGuo/network/members"><img src="https://img.shields.io/github/forks/never88gone/THLRedGuo?style=flat-square&logo=github" alt="GitHub Forks" /></a>
    <img src="https://img.shields.io/badge/Platform-Android%20%7C%20iOS%20%7C%20CarPlay%20%7C%20tvOS%20%7C%20HarmonyOS%20%7C%20Windows%20%7C%20macOS%20%7C%20Switch-blue?style=flat-square" alt="Supported Platforms" />
    <a href="https://flutter.dev"><img src="https://img.shields.io/badge/Flutter-3.44+-02569B?style=flat-square&logo=flutter&logoColor=white" alt="Flutter SDK" /></a>
    <a href="https://testflight.apple.com/join/rkvvdp7J"><img src="https://img.shields.io/badge/TestFlight-Public%20Beta-black?style=flat-square&logo=apple" alt="Apple TestFlight" /></a>
    <a href="https://t.me/tanghulutvos"><img src="https://img.shields.io/badge/Telegram-Group-26A5E4?style=flat-square&logo=telegram&logoColor=white" alt="Telegram Group" /></a>
  </p>

  <p>
    <a href="https://testflight.apple.com/join/rkvvdp7J"><strong>加入 Apple TestFlight 公测</strong></a>
    &nbsp;·&nbsp;
    <a href="https://github.com/never88gone/THLRedGuo/releases"><strong>下载 Release 安装包</strong></a>
    &nbsp;·&nbsp;
    <a href="https://t.me/tanghulutvos"><strong>加入 Telegram 群组</strong></a>
  </p>

  <p>
    <a href="#界面预览">界面预览</a> ·
    <a href="#核心能力">核心能力</a> ·
    <a href="#平台支持矩阵">平台支持矩阵</a> ·
    <a href="#常见问题">常见问题</a> ·
    <a href="#构建说明">构建说明</a>
  </p>
</div>

---

## 这是什么

**糖葫芦Haw**（`THLRedLook`）是一款全平台独立短剧聚合播放器，覆盖 **Flutter（Android / iOS / Windows / macOS）**、**Apple tvOS 原生**、**HarmonyOS NEXT 原生**与 **Nintendo Switch 原生**。

你只需装好对应平台的安装包即可直接浏览、搜索、追剧、下载和播放。无需注册账号，不经中转服务器，规则解析与音视频硬件解码都在你自己的设备上完成。

> **免责声明**：本项目仅供编程技术交流与跨平台/原生客户端架构研究（Flutter / Apple tvOS / HarmonyOS NEXT），严禁用于商业牟利或侵权用途。本软件为纯本地端侧播放工具，不存储、不分发任何音视频资源。

> **关于数据源**：GitHub Releases 与 TestFlight 提供的安装包已内置数据源，安装即用。开源仓库源码不再托管 JS 数据源源文件（使用人数增多后，相关厂商会调整策略并触发风控，影响接口稳定性）；如需自行编译调试，请自行准备并适配符合规范的数据源脚本。

---

## 快速获取

| 渠道 | 适用平台 | 说明 |
| :--- | :--- | :--- |
| **[Apple TestFlight 公测](https://testflight.apple.com/join/rkvvdp7J)** | iOS / iPadOS / Apple tvOS | 点开链接直接加入公测，更新跟随 TestFlight 推送 |
| **[GitHub Releases](https://github.com/never88gone/THLRedGuo/releases)** | Android / Android TV / Windows / macOS / HarmonyOS NEXT / Nintendo Switch | 下载对应平台的安装包，Windows 为免安装绿色便携版，Switch 为原生 `.nro` 包 |
| **[Telegram 官方群组](https://t.me/tanghulutvos)** | 交流与反馈（`@tanghulutvos`） | 问题反馈、版本动态与多端使用交流 |

---

## 界面预览

### 桌面端 (Windows / macOS)

| 桌面端宽屏分栏全景 | 桌面端高清播放与选集 |
| :---: | :---: |
| <img src="assets/screenshots/desktop_overview.png" width="440" alt="桌面端全景" /> | <img src="assets/screenshots/desktop_player.png" width="440" alt="桌面端播放器" /> |

### 移动端 (iOS / Android)

| 首页发现与分类 | 搜索与关键词联想 | 热播短剧排行榜 |
| :---: | :---: | :---: |
| <img src="assets/screenshots/mobile_home.png" width="180" alt="首页发现" /> | <img src="assets/screenshots/mobile_search.png" width="180" alt="搜索联想" /> | <img src="assets/screenshots/mobile_rankings.png" width="180" alt="短剧榜单" /> |

| 剧集详情与选集 | 竖屏沉浸式播放 | 横屏全屏影院模式 |
| :---: | :---: | :---: |
| <img src="assets/screenshots/mobile_detail.png" width="180" alt="剧集详情" /> | <img src="assets/screenshots/mobile_player_portrait.png" width="180" alt="竖屏播放" /> | <img src="assets/screenshots/mobile_player_fullscreen.png" width="260" alt="横屏播放" /> |

### 鸿蒙原生端 (HarmonyOS NEXT)

| 鸿蒙端首页与流式分页 | 鸿蒙端短剧选集与沉浸播放 |
| :---: | :---: |
| <img src="assets/screenshots/harmonyos_home.png" width="220" alt="鸿蒙端首页" /> | <img src="assets/screenshots/harmonyos_player.png" width="220" alt="鸿蒙端播放器" /> |

### 客厅大屏端 (Apple tvOS)

| tvOS 首页瀑布流 | tvOS 剧集详情与选集 |
| :---: | :---: |
| <img src="assets/screenshots/tvos_home.png" width="380" alt="tvOS首页" /> | <img src="assets/screenshots/tvos_detail.png" width="380" alt="tvOS详情" /> |

| tvOS 热播排行榜 | tvOS 全屏播放与控制层 |
| :---: | :---: |
| <img src="assets/screenshots/tvos_rankings.png" width="380" alt="tvOS榜单" /> | <img src="assets/screenshots/tvos_player.png" width="380" alt="tvOS播放器" /> |

### 车载大屏端 (Apple CarPlay)

| CarPlay 继续观看（多列卡片） | CarPlay 剧集详情与区间选集 |
| :---: | :---: |
| <img src="assets/screenshots/carplay_continue.png" width="380" alt="CarPlay继续观看卡片" /> | <img src="assets/screenshots/carplay_detail.png" width="380" alt="CarPlay剧集详情与区间选集" /> |

| CarPlay 片库（离线与收藏卡片） | CarPlay 车载音频播控页 |
| :---: | :---: |
| <img src="assets/screenshots/carplay_offline.png" width="380" alt="CarPlay离线与收藏卡片" /> | <img src="assets/screenshots/carplay_player.png" width="380" alt="CarPlay车载音频播控页" /> |

### 掌机端 (Nintendo Switch)

| Switch 首页发现与分类 | Switch 播放器与多季选集 |
| :---: | :---: |
| <img src="assets/screenshots/switch_home.png" width="380" alt="Switch首页发现" /> | <img src="assets/screenshots/switch_player.png" width="380" alt="Switch播放器" /> |

| Switch 热播排行榜 | Switch 系统设置与同步 |
| :---: | :---: |
| <img src="assets/screenshots/switch_rankings.png" width="380" alt="Switch排行榜" /> | <img src="assets/screenshots/switch_settings.png" width="380" alt="Switch设置" /> |

| Switch 沉浸式推荐视频流 |
| :---: |
| <img src="assets/screenshots/switch_feed.png" width="560" alt="Switch推荐视频流" /> |

---

## 核心能力

### 通勤、沙发、书桌、开车各有一套交互

- **手机与平板顺手切集**：竖屏上下滑屏跟手换集，长按 3 倍速快进；横屏手势调节音量、亮度与进度，支持系统级画中画（PiP）。
- **Apple CarPlay 开车听剧**：用多列海报卡片浏览「继续观看」「推荐」「片库（离线剧集与收藏）」，接入 `CPNowPlayingTemplate` 原生播控页，支持 `0.75x ~ 2.0x` 倍速、快进/快退 10 秒、区间选集、方向盘按键切集，并与手机进度双向同步。
- **客厅大屏打开即看**：Apple tvOS 原生 SwiftUI 工程取消阻塞开屏动画，冷启动直达主页；内置 Siri Remote 焦点引擎、播放器顶部时钟、Top Shelf 桌面货架与 17 套主题图标。Android TV 同步适配遥控器焦点导航。
- **电脑端能拷进 U 盘带着走**：桌面端宽屏分栏配合 libmpv 硬件解码、无边框标题栏与可缩放迷你画中画。Windows 便携版默认把设置、缓存、数据源与下载都放进程序同级的 `THLData/` 目录，不写注册表或 `%APPDATA%` / `%LOCALAPPDATA%`；目录在程序目录下时自动保存为相对路径，换台电脑插上就能接着看。

### 播放与片库管理更省心

- **硬件解码与边下边解**：iOS、Apple tvOS、HarmonyOS NEXT 原生支持加密短剧流式边下边解，配合多清晰度切换、双播放器连播预加载与实时弹幕，减少切集等待。
- **找剧和追剧一站完成**：支持真人剧、漫剧、AI 短剧多分类切换与触底无限分页，合集与短视频带有封面角标和类型标签；实时联想搜索、官方系列多季聚合、正序/倒序选集与按范围批量下载（超 500 集自动分批提示）。
- **本地收藏与隐私保护**：追剧收藏、历史记录与断点续播保存在本机（iOS / tvOS 支持 iCloud 进度同步）。内置九宫格手势锁屏、后台多任务防窥虚化与独立私密短剧库。
- **Liquid Glass 液态玻璃界面**：iOS、tvOS 及桌面端统一升级液态玻璃导航栏、胶囊标签、播控浮层与弹窗材质，深浅色主题下层次清晰。

---

## 平台支持矩阵

| 平台 | 架构与特性 | 交付产物 |
| :--- | :--- | :--- |
| **Android / Android TV** | Flutter + NDK；适配手机、折叠屏与电视大屏，支持竖屏滑屏、画中画（PiP）与遥控器焦点导航 | APK / AAB |
| **iOS / iPadOS / CarPlay** | 原生画中画（PiP）、CarPlay 车载音频听剧与原生播控、后台续播、深浅色自适应、双屏折叠适配与 iCloud 进度同步 | TestFlight / IPA |
| **HarmonyOS NEXT** | 独立原生工程（`harmonyos/`），ArkTS + ArkUI 架构，集成 OpenSSL CENC 流式解密与 AVPlayer 硬解 | 签名 HAP 安装包 |
| **Apple tvOS** | 独立原生工程（`tvos/`），SwiftUI + Siri Remote 焦点引擎 + AVKit 渲染、Top Shelf 桌面货架与 17 套主题图标 | tvOS IPA（Xcode 工程） |
| **Windows / macOS** | 桌面端自适应分栏视窗、libmpv 硬件解码、无边框可缩放画中画、HEVC 防绿边优化与 Windows 纯绿色便携存储 | 免安装绿色便携包 / PKG |
| **Nintendo Switch** | 独立原生工程（`switch/`），C++17 + Borealis + libmpv + QuickJS + mbedTLS，支持手柄焦点导航、沉浸式推荐视频流、CENC 解密、离线下载、扫码/短信/加密局域网配对登录与 WebDAV 跨端同步 | NRO（GitHub Releases） |

---

## 常见问题

**需要注册登录或连接自建服务器吗？**  
不需要。应用打开即可浏览与播放，网络请求、规则解析与解密都在设备本地运行，收藏与观看记录默认保存在本机。

**GitHub Release 安装包和自己编译有什么区别？**  
GitHub Releases 和 TestFlight 的安装包已内置数据源，下载后直接可用。开源仓库源码不包含 JS 数据源源文件，自行编译调试需要自备符合规范的数据源脚本。

**Windows 便携版会把缓存和下载写到 C 盘系统目录吗？**  
默认不会。所有设置、账号凭证、数据源、WebView2 缓存与下载文件都保存在程序同级的 `THLData/` 目录中。你也可以在「设置 → 存储管理」中切换到自定义目录；路径位于程序目录下时会记录为相对路径，方便整体迁移到 U 盘。

---

## 构建说明

### Flutter 客户端 (Android / iOS / Windows / macOS)

```bash
# 获取依赖与启动运行
fvm flutter pub get
fvm flutter run

# 构建 Windows x64 绿色便携发布包（产物位于 build/windows/x64/runner/Release/）
fvm flutter build windows --release
```

### 鸿蒙原生端 (HarmonyOS NEXT)

```bash
cd harmonyos

# 执行构建并输出签名 HAP（产物位于 entry/build/default/outputs/default/entry-default-signed.hap）
hvigorw --mode module -p module=entry@default -p product=default assembleHap
```

### Apple tvOS 原生端

```bash
cd tvos

# 使用 Xcode 打开工程编译或通过 fastlane 打包
open THLRedLook.xcodeproj
```

### Nintendo Switch 原生端

从 GitHub Releases 下载的 `THLRedLook-1.0.0+<build>-switch.nro`（构建号与 Flutter / HarmonyOS 统一采用北京时间 `YYDDDHHmm` 规则，如 `263651540`）可直接放入 SD 卡 `/switch/` 目录，通过 Homebrew Menu 启动使用。推送至 `main` 分支（改动涉及 Switch 目录或相关构建脚本）或手动触发发布时，会自动打包 `.nro` 并滚动更新至同一个 GitHub Release 安装包集合中。

```bash
cd switch

# 方式一：使用 Docker（devkitpro/devkita64）交叉编译输出 THLRedLookSwitch.nro
make docker-switch

# 方式二：本机安装 devkitPro 与依赖后直接编译
make switch
```

---

## Star 历史趋势

<a href="https://star-history.com/#never88gone/THLRedGuo&Date">
 <picture>
   <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=never88gone/THLRedGuo&type=Date&theme=dark" />
   <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/svg?repos=never88gone/THLRedGuo&type=Date" />
   <img alt="Star History Chart" src="https://api.star-history.com/svg?repos=never88gone/THLRedGuo&type=Date" />
 </picture>
</a>
